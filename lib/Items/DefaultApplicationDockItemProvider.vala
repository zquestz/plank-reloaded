//
// Copyright (C) 2013 Rico Tzschichholz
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
   * The default container and controller class for managing application dock items on a dock.
   */
  public class DefaultApplicationDockItemProvider : ApplicationDockItemProvider {
    public DockPreferences Prefs { get; construct; }

    bool current_workspace_only;
    bool restrict_to_monitor;

    // Whether the dock watches the focus and the windows' attention, as it
    // does while restricted to some windows
    bool scope_tracking = false;

    // Whether each window was on the dock's monitor when last checked, so a
    // window moving or resizing updates the dock only when it crosses to or
    // from that monitor
    Gee.HashMap<ulong, bool> windows_on_monitor = new Gee.HashMap<ulong, bool> ();

    /**
     * Creates the default container for dock items.
     *
     * @param prefs the preferences of the dock which owns this provider
     */
    public DefaultApplicationDockItemProvider (DockPreferences prefs, File launchers_dir) {
      Object (Prefs: prefs, LaunchersDir: launchers_dir);
      Text = "DefaultApplicationDockItemProvider";
    }

    construct
    {
      Prefs.notify["CurrentWorkspaceOnly"].connect (handle_setting_changed);
      Prefs.notify["PinnedOnly"].connect (handle_pinned_only_changed);
      Prefs.notify["RestrictToMonitor"].connect (handle_restrict_to_monitor_changed);
      Prefs.notify["ActiveDisplay"].connect (handle_active_display_changed);

      WindowControl.get_wnck_screen ().window_opened.connect_after (handle_window_opened);

      current_workspace_only = Prefs.CurrentWorkspaceOnly;
      restrict_to_monitor = Prefs.RestrictToMonitor;

      if (current_workspace_only)
        connect_wnck ();

      if (restrict_to_monitor)
        connect_monitor_tracking ();

      update_scope_tracking ();
    }

    ~DefaultApplicationDockItemProvider () {
      Prefs.notify["CurrentWorkspaceOnly"].disconnect (handle_setting_changed);
      Prefs.notify["PinnedOnly"].disconnect (handle_pinned_only_changed);
      Prefs.notify["RestrictToMonitor"].disconnect (handle_restrict_to_monitor_changed);
      Prefs.notify["ActiveDisplay"].disconnect (handle_active_display_changed);

      WindowControl.get_wnck_screen ().window_opened.disconnect (handle_window_opened);

      if (current_workspace_only)
        disconnect_wnck ();

      if (restrict_to_monitor)
        disconnect_monitor_tracking ();

      if (scope_tracking)
        disconnect_scope_tracking ();
    }

    /**
     * The monitor the dock's windows are restricted to, as a rectangle in
     * device pixels like Wnck's window geometry, or null when they aren't
     * restricted or the dock's monitor isn't measured yet.
     *
     * @return the monitor, or null
     */
    internal Gdk.Rectangle? get_restricted_monitor () {
      if (!Prefs.RestrictToMonitor)
        return null;

      unowned DockController? controller = get_dock ();
      if (controller == null)
        return null;

      var monitor = controller.position_manager.get_raw_monitor_geometry ();
      if (monitor.width <= 0 || monitor.height <= 0)
        return null;

      var scale = controller.window.get_scale_factor ();
      monitor.x *= scale;
      monitor.y *= scale;
      monitor.width *= scale;
      monitor.height *= scale;

      return monitor;
    }

    /**
     * The monitor whose windows the dock's items give their minimize
     * targets to, or null for all windows. A dock restricted to its monitor
     * leaves the windows elsewhere to the docks on theirs, unless it follows
     * the active display, as then it is the one dock for every monitor.
     *
     * @return the monitor, or null
     */
    internal Gdk.Rectangle? get_icon_region_monitor () {
      if (Prefs.ActiveDisplay)
        return null;

      return get_restricted_monitor ();
    }

    /**
     * Called once the dock's monitor is measured, at first and whenever a
     * screen update changes the dock's area, as the dock may be on another
     * monitor now.
     */
    internal void dock_monitor_changed () {
      if (!restrict_to_monitor)
        return;

      refresh_windows_on_monitor ();
      update_visible_elements ();
      update_scoped_states ();

      // Windows can be on the dock's monitor now without having crossed
      // onto it
      resend_icon_regions ();
    }

    public void trigger_update_visible_elements (bool update_indicator) {
      internal_update_visible_elements (update_indicator);
    }

    protected void internal_update_visible_elements (bool update_indicator) {
      Logger.verbose ("DefaultDockItemProvider.update_visible_items ()");

      var monitor = get_restricted_monitor ();

      if (Prefs.CurrentWorkspaceOnly) {
        unowned Wnck.Workspace? active_workspace = WindowControl.get_wnck_screen ().get_active_workspace ();
        foreach (var item in internal_elements) {
          unowned TransientDockItem? transient = (item as TransientDockItem);

          item.IsAttached = (transient == null || transient.App == null || active_workspace == null
                             || WindowControl.has_window_on_workspace (transient.App, active_workspace, monitor));

          if (update_indicator && item.IsAttached) {
            unowned ApplicationDockItem? app_item = (item as ApplicationDockItem);
            if (app_item != null) {
              app_item.external_update_indicator ();
            }
          }
        }
      } else {
        foreach (var item in internal_elements) {
          unowned TransientDockItem? transient = (item as TransientDockItem);

          if (transient == null || transient.App == null) {
            item.IsAttached = true;
          } else {
            item.IsAttached = WindowControl.has_window (transient.App, monitor);
          }

          if (update_indicator && item.IsAttached) {
            unowned ApplicationDockItem? app_item = (item as ApplicationDockItem);
            if (app_item != null) {
              app_item.external_update_indicator ();
            }
          }
        }
      }

      base.update_visible_elements ();
    }

    protected override void update_visible_elements () {
      internal_update_visible_elements (true);
    }

    /**
     * {@inheritDoc}
     */
    public override void prepare () {
      // Register the pinned launchers as BAMF favorites in one call;
      // launchers pinned later are registered in connect_element ()
      var favs = new Gee.ArrayList<string> ();

      foreach (var element in internal_elements) {
        unowned ApplicationDockItem? item = (element as ApplicationDockItem);
        if (item != null && !(item is TransientDockItem))
          favs.add (item.Launcher);
      }

      Matcher.get_default ().set_favorites (favs);

      match_running_applications ();
    }

    protected override void app_opened (Bamf.Application app) {
      unowned ApplicationDockItem? found = item_for_application (app);
      if (found != null) {
        found.App = app;
        return;
      }

      // An item with this launcher already tracks another running application,
      // and takes this one's windows too
      var launcher = launcher_for_application (app);
      unowned ApplicationDockItem? owner = (launcher != null ? (item_for_uri (launcher) as ApplicationDockItem) : null);
      if (owner != null) {
        owner.merge_application (app);
        return;
      }

      if (Prefs.PinnedOnly)
        return;

      // Make sure plank never shows up if we don't want the dock item.
      if (!Prefs.ShowDockItem) {
        string? desktop_file = app.get_desktop_file ();
        if (desktop_file != null && desktop_file.has_suffix ("net.launchpad.plank.desktop")) {
          return;
        }
      }

      var new_item = new TransientDockItem.with_application (app);

      add (new_item);
    }

    void app_closed (DockItem item) {
      if (item is TransientDockItem
          && !(((TransientDockItem) item).has_unity_info ()))
        remove (item);
    }

    void connect_wnck () {
      unowned Wnck.Screen screen = WindowControl.get_wnck_screen ();

      screen.active_window_changed.connect_after (handle_window_changed);
      screen.active_workspace_changed.connect_after (handle_workspace_changed);
      screen.viewports_changed.connect_after (handle_viewports_changed);
      screen.window_closed.connect_after (handle_window_closed);
    }

    void disconnect_wnck () {
      unowned Wnck.Screen screen = WindowControl.get_wnck_screen ();

      screen.active_window_changed.disconnect (handle_window_changed);
      screen.active_workspace_changed.disconnect (handle_workspace_changed);
      screen.viewports_changed.disconnect (handle_viewports_changed);
      screen.window_closed.disconnect (handle_window_closed);
    }

    [CCode (instance_pos = -1)]
    void handle_window_changed (Wnck.Screen screen, Wnck.Window? previous) {
      update_visible_elements ();
    }

    [CCode (instance_pos = -1)]
    void handle_window_closed (Wnck.Screen screen, Wnck.Window? window) {
      update_visible_elements ();
    }

    // BAMF can report an application before Wnck has read its new window, so
    // the item looks windowless until Wnck knows it; check again then
    [CCode (instance_pos = -1)]
    void handle_window_opened (Wnck.Screen screen, Wnck.Window? window) {
      update_visible_elements ();
    }

    [CCode (instance_pos = -1)]
    void handle_workspace_changed (Wnck.Screen screen, Wnck.Workspace? previous) {
      unowned Wnck.Workspace? active_workspace = screen.get_active_workspace ();
      if (active_workspace != null && active_workspace.is_virtual ())
        return;

      update_visible_elements ();
      update_scoped_states ();
    }

    [CCode (instance_pos = -1)]
    void handle_viewports_changed (Wnck.Screen screen) {
      unowned Wnck.Workspace? active_workspace = screen.get_active_workspace ();
      if (active_workspace != null && !active_workspace.is_virtual ())
        return;

      update_visible_elements ();
      update_scoped_states ();
    }

    void handle_setting_changed () {
      if (current_workspace_only == Prefs.CurrentWorkspaceOnly)
        return;

      current_workspace_only = Prefs.CurrentWorkspaceOnly;

      if (current_workspace_only)
        connect_wnck ();
      else
        disconnect_wnck ();

      update_scope_tracking ();
      update_visible_elements ();
      update_scoped_states ();
    }

    void handle_restrict_to_monitor_changed () {
      if (restrict_to_monitor == Prefs.RestrictToMonitor)
        return;

      restrict_to_monitor = Prefs.RestrictToMonitor;

      if (restrict_to_monitor)
        connect_monitor_tracking ();
      else
        disconnect_monitor_tracking ();

      update_scope_tracking ();
      update_visible_elements ();
      update_scoped_states ();

      // Which windows get minimize targets changes with the setting
      resend_icon_regions ();
    }

    // Following the active display or not changes which windows a dock
    // restricted to its monitor gives minimize targets to
    void handle_active_display_changed () {
      if (restrict_to_monitor)
        resend_icon_regions ();
    }

    void connect_monitor_tracking () {
      unowned Wnck.Screen screen = WindowControl.get_wnck_screen ();

      screen.window_opened.connect_after (handle_tracked_window_opened);
      screen.window_closed.connect_after (handle_tracked_window_closed);

      foreach (unowned Wnck.Window window in screen.get_windows ())
        window.geometry_changed.connect_after (handle_window_geometry_changed);

      refresh_windows_on_monitor ();
    }

    void disconnect_monitor_tracking () {
      unowned Wnck.Screen screen = WindowControl.get_wnck_screen ();

      screen.window_opened.disconnect (handle_tracked_window_opened);
      screen.window_closed.disconnect (handle_tracked_window_closed);

      foreach (unowned Wnck.Window window in screen.get_windows ())
        window.geometry_changed.disconnect (handle_window_geometry_changed);

      windows_on_monitor.clear ();
    }

    // Restricted to some windows, the dock takes its items' focused and
    // urgent state from those alone, but BAMF reports both only as a whole
    // application's state changes; so the dock watches the focus, the
    // windows' attention and the windows closing itself
    void update_scope_tracking () {
      var scoped = (current_workspace_only || restrict_to_monitor);
      if (scoped == scope_tracking)
        return;

      if (scoped)
        connect_scope_tracking ();
      else
        disconnect_scope_tracking ();
    }

    void connect_scope_tracking () {
      unowned Wnck.Screen screen = WindowControl.get_wnck_screen ();

      screen.active_window_changed.connect_after (handle_scoped_active_window_changed);
      screen.window_opened.connect_after (handle_scoped_window_opened);
      screen.window_closed.connect_after (handle_scoped_window_closed);

      foreach (unowned Wnck.Window window in screen.get_windows ())
        window.state_changed.connect_after (handle_window_state_changed);

      scope_tracking = true;
    }

    void disconnect_scope_tracking () {
      unowned Wnck.Screen screen = WindowControl.get_wnck_screen ();

      screen.active_window_changed.disconnect (handle_scoped_active_window_changed);
      screen.window_opened.disconnect (handle_scoped_window_opened);
      screen.window_closed.disconnect (handle_scoped_window_closed);

      foreach (unowned Wnck.Window window in screen.get_windows ())
        window.state_changed.disconnect (handle_window_state_changed);

      scope_tracking = false;
    }

    // Checks again whether each item is focused and urgent, from its windows
    // the dock shows
    void update_scoped_states () {
      foreach (var element in internal_elements) {
        unowned ApplicationDockItem? appitem = (element as ApplicationDockItem);
        if (appitem != null)
          appitem.update_scoped_state ();
      }
    }

    [CCode (instance_pos = -1)]
    void handle_scoped_active_window_changed (Wnck.Screen screen, Wnck.Window? previous) {
      update_scoped_states ();
    }

    [CCode (instance_pos = -1)]
    void handle_scoped_window_opened (Wnck.Screen screen, Wnck.Window window) {
      window.state_changed.connect_after (handle_window_state_changed);
      update_scoped_states ();
    }

    // A window that needed attention can close while another of its
    // application's still does, which BAMF doesn't report
    [CCode (instance_pos = -1)]
    void handle_scoped_window_closed (Wnck.Screen screen, Wnck.Window window) {
      window.state_changed.disconnect (handle_window_state_changed);
      update_scoped_states ();
    }

    // A window asking for attention, or no longer, while another of its
    // application's already does leaves the application's state unchanged
    void handle_window_state_changed (Wnck.Window window, Wnck.WindowState changed_mask, Wnck.WindowState new_state) {
      if ((changed_mask & (Wnck.WindowState.DEMANDS_ATTENTION | Wnck.WindowState.URGENT)) != 0)
        update_scoped_states ();
    }

    void refresh_windows_on_monitor () {
      var monitor = get_restricted_monitor ();

      windows_on_monitor.clear ();
      foreach (unowned Wnck.Window window in WindowControl.get_wnck_screen ().get_windows ())
        windows_on_monitor[window.get_xid ()] = (monitor != null && WindowControl.window_is_on_monitor (window, monitor));
    }

    [CCode (instance_pos = -1)]
    void handle_tracked_window_opened (Wnck.Screen screen, Wnck.Window window) {
      var monitor = get_restricted_monitor ();

      window.geometry_changed.connect_after (handle_window_geometry_changed);
      windows_on_monitor[window.get_xid ()] = (monitor != null && WindowControl.window_is_on_monitor (window, monitor));
    }

    // A window closing on the dock's monitor can leave its application with
    // none there, while it still has windows elsewhere
    [CCode (instance_pos = -1)]
    void handle_tracked_window_closed (Wnck.Screen screen, Wnck.Window window) {
      window.geometry_changed.disconnect (handle_window_geometry_changed);
      windows_on_monitor.unset (window.get_xid ());

      update_visible_elements ();
    }

    // Dragging a window reports every step, so the dock is updated only
    // when the window crosses to or from its monitor
    void handle_window_geometry_changed (Wnck.Window window) {
      var monitor = get_restricted_monitor ();
      var on_monitor = (monitor != null && WindowControl.window_is_on_monitor (window, monitor));
      var xid = window.get_xid ();

      if (windows_on_monitor.has_key (xid) && windows_on_monitor[xid] == on_monitor)
        return;

      windows_on_monitor[xid] = on_monitor;
      update_visible_elements ();
      update_scoped_states ();

      // A window that came onto the dock's monitor needs its minimize
      // target, which a dock staying there gave only to the windows already
      // on it
      if (on_monitor)
        resend_icon_regions ();
    }

    // Gives the windows of the dock's items their minimize targets again,
    // as which windows get them has changed. Until the dock is first shown
    // its items have no place, and its first draw sends every target
    void resend_icon_regions () {
      unowned DockController? controller = get_dock ();
      if (controller == null || !controller.window.get_realized ())
        return;

      foreach (var element in visible_elements) {
        unowned ApplicationDockItem? appitem = (element as ApplicationDockItem);
        if (appitem != null)
          controller.window.update_icon_region (appitem);
      }
    }

    void handle_pinned_only_changed () {
      if (Prefs.PinnedOnly)
        remove_transient_items ();
      else
        match_running_applications ();
    }

    void match_running_applications () {
      var transient_items = new Gee.ArrayList<DockElement> ();
      var transient_launchers = new Gee.HashMap<string, TransientDockItem> ();

      // Match running applications to their available dock-items, and add
      // items for the others unless only pinned items are shown. A launcher
      // gets one item, which takes the windows of every application sharing it
      foreach (var app in Matcher.get_default ().active_launchers ()) {
        unowned ApplicationDockItem? found = item_for_application (app);
        if (found != null) {
          found.App = app;
          continue;
        }

        var launcher = launcher_for_application (app);
        if (launcher != null) {
          ApplicationDockItem? owner = (item_for_uri (launcher) as ApplicationDockItem);
          if (owner == null)
            owner = transient_launchers[launcher];

          if (owner != null) {
            owner.merge_application (app);
            continue;
          }
        }

        if (Prefs.PinnedOnly)
          continue;

        var new_item = new TransientDockItem.with_application (app);
        if (launcher != null)
          transient_launchers[launcher] = new_item;

        transient_items.add (new_item);
      }

      add_all (transient_items);
    }

    void remove_transient_items () {
      var transient_items = new Gee.ArrayList<DockElement> ();

      foreach (var element in internal_elements) {
        if (element is TransientDockItem)
          transient_items.add (element);
      }

      remove_all (transient_items);
    }

    protected override void connect_element (DockElement element) {
      base.connect_element (element);

      unowned ApplicationDockItem? appitem = (element as ApplicationDockItem);
      if (appitem != null) {
        appitem.app_closed.connect (app_closed);
        appitem.pin_launcher.connect (pin_item);

        // Its state was set before it joined the dock, from all its windows
        if (scope_tracking)
          appitem.update_scoped_state ();

        // Launchers loaded at startup were registered together in prepare ()
        if (Container != null && !(appitem is TransientDockItem)) {
          var favs = new Gee.ArrayList<string> ();
          favs.add (appitem.Launcher);
          Matcher.get_default ().set_favorites (favs);
        }
      }
    }

    protected override void disconnect_element (DockElement element) {
      base.disconnect_element (element);

      unowned ApplicationDockItem? appitem = (element as ApplicationDockItem);
      if (appitem != null) {
        appitem.app_closed.disconnect (app_closed);
        appitem.pin_launcher.disconnect (pin_item);
      }
    }

    protected override void handle_item_deleted (DockItem item) {
      unowned Bamf.Application? app = null;
      if (item is ApplicationDockItem)
        app = ((ApplicationDockItem) item).App;

      if (app == null || !app.is_running () || Prefs.PinnedOnly) {
        remove (item);
        return;
      }

      var new_item = new TransientDockItem.with_application (app);
      item.copy_values_to (new_item);
      ((ApplicationDockItem) item).move_merged_applications_to (new_item);

      replace (new_item, item);
    }

    public void pin_item (DockItem item) {
      if (!internal_elements.contains (item)) {
        critical ("Item '%s' does not exist in this DockItemProvider.", item.describe ());
        return;
      }

      Logger.verbose ("DefaultDockItemProvider.pin_item ('%s[%s]')", item.describe (), item.DockItemFilename);

      unowned ApplicationDockItem? app_item = (item as ApplicationDockItem);
      if (app_item == null)
        return;

      // delay automatic add of new dockitems while creating this new one
      delay_items_monitor ();

      if (item is TransientDockItem) {
        var dockitem_file = Factory.item_factory.make_dock_item (item.Launcher, LaunchersDir);
        if (dockitem_file != null) {
          var new_item = new ApplicationDockItem.with_dockitem_file (dockitem_file);
          item.copy_values_to (new_item);
          app_item.move_merged_applications_to (new_item);

          replace (new_item, item);
        }
      } else {
        if (!(app_item.is_running () || app_item.has_unity_info ()))
          remove (item);
        item.delete ();
      }

      resume_items_monitor ();
    }
  }
}
