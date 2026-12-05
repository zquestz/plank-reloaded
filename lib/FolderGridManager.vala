//
// Copyright (C) 2026 Plank Reloaded Developers
//
// This file is part of Plank.
//
// Plank is free software: you can redistribute it and/or modify
// it under the terms of the GNU General Public License as published by
// the Free Software Foundation, either version 3 of the License, or
// (at your option) any later version.
//
// Plank is distributed in the hope that it will be useful,
// but WITHOUT ANY WARRANTY; without even the implied warranty of
// MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
// GNU General Public License for more details.
//
// You should have received a copy of the GNU General Public License
// along with this program.  If not, see <http://www.gnu.org/licenses/>.
//

namespace Plank {
  /**
   * Shows the grid popup of a folder in the Grid style when it is clicked.
   * The open popup is handled like window previews: the dock stays hovered,
   * zoomed, and keeps the folder hovered, so the pointer can cross over to
   * the popup. The popup closes when the pointer rests on another item, and
   * once the pointer has been away from the popup, the folder and the dock
   * for a moment.
   */
  internal class FolderGridManager : GLib.Object {
    // How often the pointer is checked while the popup is open
    const uint POLL_INTERVAL = 100U;
    // How long the pointer may be away before the popup closes, counted from
    // the first poll that finds it away
    const uint CLOSE_DELAY = 250U;

    public DockController controller { private get; construct; }

    FolderGridWindow popup;

    /**
     * The folder whose launchers the popup shows, while it is open.
     */
    internal FileDockItem? shown_item { get; private set; default = null; }

    // Where the popup was anchored, and the dock it was anchored to
    int anchor_x;
    int anchor_y;
    Gtk.PositionType shown_position;
    Gdk.Rectangle shown_dock_region;
    Gdk.Rectangle shown_area;

    uint poll_timer_id = 0U;
    int64 away_since = 0;

    public FolderGridManager (DockController controller) {
      GLib.Object (controller : controller);
    }

    construct
    {
      popup = new FolderGridWindow ();
      popup.activated.connect (entry_activated);
      popup.open_folder_requested.connect (open_folder);

      controller.hide_manager.notify["Hidden"].connect (hidden_changed);
      controller.drag_manager.notify["InternalDragActive"].connect (drag_changed);
      controller.drag_manager.notify["ExternalDragActive"].connect (drag_changed);
      unowned Wnck.Screen screen = WindowControl.get_wnck_screen ();
      screen.active_workspace_changed.connect (workspace_changed);
      screen.viewports_changed.connect (workspace_changed);
    }

    ~FolderGridManager () {
      popup.activated.disconnect (entry_activated);
      popup.open_folder_requested.disconnect (open_folder);

      controller.hide_manager.notify["Hidden"].disconnect (hidden_changed);
      controller.drag_manager.notify["InternalDragActive"].disconnect (drag_changed);
      controller.drag_manager.notify["ExternalDragActive"].disconnect (drag_changed);
      unowned Wnck.Screen screen = WindowControl.get_wnck_screen ();
      screen.active_workspace_changed.disconnect (workspace_changed);
      screen.viewports_changed.disconnect (workspace_changed);

      dismiss ();
      popup.destroy ();
    }

    /**
     * Whether the popup is showing.
     */
    internal bool is_open () {
      return popup.visible;
    }

    /**
     * Opens a folder's popup, or closes it when it is the one open.
     *
     * @param item the folder
     */
    internal void toggle (FileDockItem item) {
      if (is_open () && shown_item == item) {
        close ();
        return;
      }

      show (item);
    }

    /**
     * Shows a folder's launchers again, when its popup is open, after the
     * folder's contents changed.
     *
     * @param item the folder
     */
    internal void refresh (FileDockItem item) {
      if (is_open () && shown_item == item)
        show (item);
    }

    /**
     * Hides the popup, leaving the dock's hover to the caller: a click,
     * scroll, menu or drag on the dock, the dock hiding, or another item
     * hovered.
     */
    internal void dismiss () {
      if (poll_timer_id > 0U) {
        GLib.Source.remove (poll_timer_id);
        poll_timer_id = 0U;
      }

      shown_item = null;
      popup.clear ();
    }

    // Like dismiss (), but then the dock rechecks whether the pointer still
    // hovers it, since the pointer may have left while the popup kept the
    // dock hovered
    void close () {
      var was_open = is_open ();

      dismiss ();

      if (was_open)
        controller.window.recheck_hovered ();
    }

    void show (FileDockItem item) {
      if (!controller.VisibleItems.contains (item)) {
        close ();
        return;
      }

      // The popup takes the place of the folder's tooltip and of any window
      // previews
      controller.hover.hide ();
      controller.preview_manager.dismiss ();

      unowned PositionManager position_manager = controller.position_manager;

      // The tooltip's anchor is past the item at its full zoom, so the popup
      // clears the zoomed icon however far the zoom goes
      position_manager.get_hover_position (item, out anchor_x, out anchor_y);
      shown_position = position_manager.Position;
      shown_dock_region = position_manager.get_dock_window_region ();
      shown_area = position_manager.get_monitor_geometry ();

      popup.show_entries (item.Text, item.get_grid_entries (), shown_position,
                          anchor_x, anchor_y, shown_area, position_manager.IconSize);

      shown_item = item;
      away_since = 0;

      // The open popup keeps the dock hovered and zoomed
      controller.hide_manager.update_hovered ();

      if (poll_timer_id == 0U)
        poll_timer_id = Gdk.threads_add_timeout (POLL_INTERVAL, poll);
    }

    void entry_activated (GLib.File file) {
      // Kept past close (), which drops shown_item
      FileDockItem? item = shown_item;

      close ();

      if (item != null)
        item.launch_entry (file);
      else
        System.get_default ().launch (file);
    }

    void open_folder () {
      // Kept past close (), which drops shown_item
      FileDockItem? item = shown_item;

      close ();

      if (item != null)
        item.open_in_file_browser ();
    }

    bool poll () {
      if (shown_item == null || !controller.VisibleItems.contains (shown_item) || item_moved ()) {
        poll_timer_id = 0U;
        close ();
        return false;
      }

      if (pointer_in_zone ()) {
        away_since = 0;
        return true;
      }

      var now = GLib.get_monotonic_time ();
      if (away_since == 0) {
        away_since = now;
      } else if (now - away_since >= (int64) CLOSE_DELAY * 1000) {
        poll_timer_id = 0U;
        close ();
        return false;
      }

      return true;
    }

    // Whether the item moved since the popup opened: the dock changed edge,
    // window or area, or the item moved along the dock with its neighbors
    bool item_moved () {
      unowned PositionManager position_manager = controller.position_manager;

      if (position_manager.Position != shown_position
          || position_manager.get_dock_window_region () != shown_dock_region
          || position_manager.get_monitor_geometry () != shown_area)
        return true;

      int x, y;
      position_manager.get_hover_position (shown_item, out x, out y);

      return (position_manager.is_horizontal_dock () ? x != anchor_x : y != anchor_y);
    }

    bool pointer_in_zone () {
      unowned PositionManager position_manager = controller.position_manager;

      int x, y;
      controller.hide_manager.get_pointer_position (out x, out y);

      var window_region = position_manager.get_dock_window_region ();

      var item_region = position_manager.get_hover_region_for_element (shown_item);
      item_region.x += window_region.x;
      item_region.y += window_region.y;

      var dock_region = position_manager.get_cursor_region ();
      dock_region.x += window_region.x;
      dock_region.y += window_region.y;

      return point_in_preview_zone (shown_position, x, y, popup.shown_region, item_region, dock_region);
    }

    void hidden_changed () {
      if (controller.hide_manager.Hidden)
        dismiss ();
    }

    void drag_changed () {
      unowned DragManager drag_manager = controller.drag_manager;

      if (drag_manager.InternalDragActive || drag_manager.ExternalDragActive)
        dismiss ();
    }

    void workspace_changed () {
      close ();
    }
  }
}
