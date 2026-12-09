//
// Copyright (C) 2026 Plank Reloaded Developers
//
// This program is free software: you can redistribute it and/or modify
// it under the terms of the GNU General Public License as published by
// the Free Software Foundation, either version 3 of the License, or
// (at your option) any later version.
//
// This program is distributed in the hope that it will be useful,
// but WITHOUT ANY WARRANTY; without even the implied warranty of
// MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
// GNU General Public License for more details.
//
// You should have received a copy of the GNU General Public License
// along with this program.  If not, see <http://www.gnu.org/licenses/>.
//

using Plank;

namespace Docky {
  /**
   * Where the history window opens.
   */
  public enum ClippyPlacement {
    /** Centred on the active window. */
    ACTIVE_WINDOW,
    /** Next to the pointer. */
    POINTER,
    /** Centre of the monitor with the pointer. */
    SCREEN_CENTER,
    /** At the dock icon that was clicked. */
    DOCK_ICON
  }

  /**
   * Clipboard history with previews of text, images and hex colors. Driven
   * by the keyboard; closes when it loses the focus.
   */
  public class ClippyPopup : Gtk.Window {
    private const int POINTER_GAP = 12;

    // Small, medium, large: window width, text lines, characters per line,
    // image height, list height cap
    private const int[] SIZE_WIDTH = { 340, 400, 560 };
    private const int[] SIZE_LINES = { 2, 4, 8 };
    private const int[] SIZE_CHARS = { 34, 42, 60 };
    private const int[] SIZE_IMAGE_HEIGHT = { 80, 150, 280 };
    private const int[] SIZE_MAX_HEIGHT = { 420, 520, 760 };

    private int window_width;
    private int max_list_height;
    private int preview_lines;
    private int image_max_width;
    private int image_max_height;
    private int text_width_chars;

    /**
     * The window that was active when the history opened, to paste into;
     * 0 if none.
     */
    public ulong target_xid { get; private set; default = 0; }

    private const string CSS = """
      .clippy-popup { background-color: @theme_bg_color; border: 1px solid @borders; }
      .clippy-popup list { background: transparent; }
      .clippy-popup row { padding: 8px 10px; border-radius: 0; }
      .clippy-popup .clippy-number { opacity: 0.5; font-size: 90%; }
      .clippy-popup .clippy-meta { opacity: 0.6; font-size: 85%; }
      .clippy-popup .clippy-title { font-weight: bold; }
    """;

    // Header, hint and margins
    private const int CHROME_HEIGHT = 110;
    private const uint FOCUS_CHECK_DELAY = 400;
    private const uint ZONE_CHECK_INTERVAL = 100;

    // Added to the screen once per process
    private static Gtk.CssProvider? css_provider = null;

    public signal void item_chosen (ClippyClipboardItem item);
    public signal void clear_requested ();
    public signal void screenshot_requested ();
    public signal void edit_requested (ClippyClipboardItem item);
    public signal void remove_requested (ClippyClipboardItem item);

    private Gtk.ListBox list;
    private Gtk.ScrolledWindow scroller;
    private Gtk.Button clear_button;
    private bool paste_mode;
    private bool drawing_busy;
    private uint focus_check_id = 0U;
    private Gee.ArrayList<ClippyClipboardItem> items;
    // The rows' quick pick numbers, renumbered when a row is removed
    private Gee.ArrayList<Gtk.Label> numbers = new Gee.ArrayList<Gtk.Label> ();
    private bool closing = false;

    // Set when the window closed on focus loss (for the reopen guard)
    public bool closed_by_focus_loss { get; private set; default = false; }

    // Opened from the dock icon, the pointer crosses a band between the icon
    // and the window, where a window manager that focuses on pointer entry
    // gives the focus to whatever lies under it. Focus lost there does not
    // close the window until the pointer leaves the band, the icon and the
    // dock without the focus coming back, as with hover previews
    private bool has_zone = false;
    private Gtk.PositionType zone_position;
    private Gdk.Rectangle zone_window;
    private Gdk.Rectangle zone_item;
    private Gdk.Rectangle zone_dock;
    private uint zone_check_id = 0U;

    // Enter, Space and 1-9 act on key release, so the key's auto-repeat cannot
    // reach the window the entry is pasted into
    private uint pending_key = 0U;
    private int pending_index = -1;

    /**
     * @param clips the history, newest first
     * @param preview_size 0 small, 1 medium, 2 large
     * @param paste_mode whether choosing an entry also pastes it
     * @param drawing_busy whether a screenshot or drawing is under way
     */
    public ClippyPopup (Gee.List<ClippyClipboardItem> clips, uint preview_size, bool paste_mode,
                        bool drawing_busy) {
      GLib.Object (type: Gtk.WindowType.TOPLEVEL);
      this.paste_mode = paste_mode;
      this.drawing_busy = drawing_busy;

      int size = (int) uint.min (preview_size, 2);
      window_width = SIZE_WIDTH[size];
      max_list_height = SIZE_MAX_HEIGHT[size];
      preview_lines = SIZE_LINES[size];
      image_max_width = window_width - 48;
      image_max_height = SIZE_IMAGE_HEIGHT[size];
      text_width_chars = SIZE_CHARS[size];

      items = new Gee.ArrayList<ClippyClipboardItem> ();
      items.add_all (clips);

      decorated = false;
      resizable = false;
      skip_taskbar_hint = true;
      skip_pager_hint = true;
      type_hint = Gdk.WindowTypeHint.DIALOG;
      set_keep_above (true);
      title = _("Clipboard");
      // Plank's windows share one WM_CLASS, so window manager rules single
      // this one out by its role. Users put it in their configuration, so it
      // must not change
      role = "clipboard";

      get_style_context ().add_class ("clippy-popup");
      install_css (get_screen ());

      build_ui ();

      key_press_event.connect (on_key_press);
      key_release_event.connect (on_key_release);
      focus_out_event.connect (() => {
        if (pointer_in_zone ()) {
          watch_zone ();
        } else {
          close_on_focus_loss ();
        }
        return false;
      });
      focus_in_event.connect (() => {
        stop_zone_watch ();
        return false;
      });
      destroy.connect (() => {
        if (focus_check_id > 0U) {
          GLib.Source.remove (focus_check_id);
          focus_check_id = 0U;
        }
        stop_zone_watch ();
      });
    }

    private static void install_css (Gdk.Screen screen) {
      if (css_provider != null) {
        return;
      }

      css_provider = new Gtk.CssProvider ();
      try {
        css_provider.load_from_data (CSS);
        Gtk.StyleContext.add_provider_for_screen (screen, css_provider,
                                                  Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION);
      } catch (Error e) {
        warning ("Clippy CSS: %s", e.message);
      }
    }

    private void build_ui () {
      var outer = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
      outer.margin = 8;

      var header = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
      var title_label = new Gtk.Label (_("Clipboard"));
      title_label.get_style_context ().add_class ("clippy-title");
      title_label.halign = Gtk.Align.START;
      header.pack_start (title_label, true, true, 0);

      // Reached with Alt and its access key, as it never takes the focus
      clear_button = new Gtk.Button.with_mnemonic (_("_Clear All"));
      clear_button.relief = Gtk.ReliefStyle.NONE;
      clear_button.can_focus = false;
      clear_button.sensitive = items.size > 0;
      clear_button.clicked.connect (() => {
        clear_requested ();
        close_popup ();
      });
      header.pack_end (clear_button, false, false, 0);

      var screenshot_button = new Gtk.Button.from_icon_name ("edit-cut-symbolic",
                                                             Gtk.IconSize.BUTTON);
      screenshot_button.relief = Gtk.ReliefStyle.NONE;
      screenshot_button.can_focus = false;
      screenshot_button.sensitive = !drawing_busy;
      screenshot_button.tooltip_text = _("Select an Area of the Screen");
      screenshot_button.clicked.connect (() => {
        screenshot_requested ();
        close_popup ();
      });
      header.pack_end (screenshot_button, false, false, 0);
      outer.pack_start (header, false, false, 0);

      list = new Gtk.ListBox ();
      list.selection_mode = Gtk.SelectionMode.BROWSE;
      list.activate_on_single_click = true;
      list.row_activated.connect ((row) => choose (row.get_index ()));

      // Shown whenever the list is empty, also once its last entry is removed
      var empty = new Gtk.Label (_("Clipboard is currently empty."));
      empty.margin = 16;
      empty.get_style_context ().add_class ("clippy-meta");
      list.set_placeholder (empty);
      empty.show ();

      for (int i = 0; i < items.size; i++) {
        list.add (create_row (items[i], i));
      }

      scroller = new Gtk.ScrolledWindow (null, null);
      scroller.hscrollbar_policy = Gtk.PolicyType.NEVER;
      scroller.vscrollbar_policy = Gtk.PolicyType.AUTOMATIC;
      scroller.propagate_natural_height = true;
      scroller.max_content_height = max_list_height;
      scroller.add (list);
      outer.pack_start (scroller, true, true, 0);

      var hint = new Gtk.Label (paste_mode
        ? _("Paste: Enter or 1-9 · Remove: Delete · Close: Esc")
        : _("Copy: Enter or 1-9 · Remove: Delete · Close: Esc"));
      hint.get_style_context ().add_class ("clippy-meta");
      // Wrap within the window rather than widen it, as translations run long
      hint.wrap = true;
      hint.max_width_chars = 1;
      hint.justify = Gtk.Justification.CENTER;
      outer.pack_start (hint, false, false, 0);

      add (outer);
      set_size_request (window_width, -1);
    }

    private Gtk.ListBoxRow create_row (ClippyClipboardItem item, int index) {
      var box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);

      var number = new Gtk.Label (index < 9 ? (index + 1).to_string () : "");
      number.get_style_context ().add_class ("clippy-number");
      number.valign = Gtk.Align.START;
      number.width_chars = 1;
      box.pack_start (number, false, false, 0);
      numbers.add (number);

      var content = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);

      if (item.item_type == ClippyClipboardItem.Type.IMAGE && item.image != null) {
        // Scaled in device pixels, so the preview stays sharp on HiDPI
        int scale = int.max (1, get_scale_factor ());
        var pixbuf = item.get_preview (image_max_width * scale, image_max_height * scale);
        var preview = new Gtk.Image.from_surface (Gdk.cairo_surface_create_from_pixbuf (pixbuf, scale, null));
        preview.halign = Gtk.Align.START;
        content.pack_start (preview, false, false, 0);

        var meta = new Gtk.Label (_("Image %d×%d").printf (item.image.get_width (), item.image.get_height ()));
        meta.halign = Gtk.Align.START;
        meta.get_style_context ().add_class ("clippy-meta");
        content.pack_start (meta, false, false, 0);
      } else {
        var line = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);

        var color = item.parse_hex_color ();
        if (color != null) {
          var swatch = new Gtk.DrawingArea ();
          swatch.set_size_request (18, 18);
          swatch.valign = Gtk.Align.START;
          swatch.draw.connect ((cr) => {
            cr.set_source_rgba (color.red, color.green, color.blue, color.alpha);
            cr.rectangle (0, 0, 18, 18);
            cr.fill ();
            return false;
          });
          line.pack_start (swatch, false, false, 0);
        }

        // A wrapped label must fill the row, or GTK shrinks it to width_chars
        var label = new Gtk.Label (item.get_preview_text (preview_lines, preview_lines * text_width_chars * 2));
        label.halign = Gtk.Align.FILL;
        label.xalign = 0;
        label.wrap = true;
        label.wrap_mode = Pango.WrapMode.WORD_CHAR;
        label.lines = preview_lines;
        label.ellipsize = Pango.EllipsizeMode.END;
        label.width_chars = text_width_chars;
        label.max_width_chars = text_width_chars;
        label.hexpand = true;
        line.pack_start (label, true, true, 0);
        content.pack_start (line, false, false, 0);

        var line_count = item.get_line_count ();
        if (line_count > preview_lines) {
          var meta = new Gtk.Label (ngettext ("%d line", "%d lines", (ulong) line_count).printf (line_count));
          meta.halign = Gtk.Align.START;
          meta.get_style_context ().add_class ("clippy-meta");
          content.pack_start (meta, false, false, 0);
        }
      }

      box.pack_start (content, true, true, 0);

      if (item.item_type == ClippyClipboardItem.Type.IMAGE && item.image != null && !drawing_busy) {
        var edit_button = new Gtk.Button.from_icon_name ("document-edit-symbolic",
                                                         Gtk.IconSize.BUTTON);
        edit_button.relief = Gtk.ReliefStyle.NONE;
        edit_button.can_focus = false;
        edit_button.valign = Gtk.Align.START;
        edit_button.tooltip_text = _("Draw on the Image (E)");
        edit_button.clicked.connect (() => edit (item));
        box.pack_end (edit_button, false, false, 0);
      }

      var row = new Gtk.ListBoxRow ();
      row.add (box);
      return row;
    }

    private void choose (int index) {
      if (index < 0 || index >= items.size) {
        return;
      }

      item_chosen (items[index]);
      close_popup ();
    }

    private void edit (ClippyClipboardItem item) {
      edit_requested (item);
      close_popup ();
    }

    private void edit_selected () {
      var row = list.get_selected_row ();
      if (row == null) {
        return;
      }

      var item = items[row.get_index ()];
      if (item.item_type == ClippyClipboardItem.Type.IMAGE && item.image != null && !drawing_busy) {
        edit (item);
      }
    }

    /**
     * Matches Latin shortcuts by keyval, with a keycode fallback for
     * non-Latin layouts.
     */
    public static bool is_key (Gdk.EventKey event, uint keyval) {
      uint typed = Gdk.keyval_to_lower (event.keyval);
      if (typed == keyval) {
        return true;
      }
      if (typed >= Gdk.Key.a && typed <= Gdk.Key.z) {
        return false;
      }

      Gdk.KeymapKey[] keys;
      if (Gdk.Keymap.get_for_display (event.window.get_display ()).get_entries_for_keyval (keyval, out keys)) {
        foreach (var key in keys) {
          if (key.keycode == event.hardware_keycode) {
            return true;
          }
        }
      }
      return false;
    }

    // Removes the selected entry and keeps the window open, with the next
    // entry selected
    private void remove_selected () {
      var row = list.get_selected_row ();
      if (row == null) {
        return;
      }

      int index = row.get_index ();
      var item = items[index];
      items.remove_at (index);
      numbers.remove_at (index);
      row.destroy ();
      // A held key now points at another row
      pending_key = 0U;
      pending_index = -1;

      for (int i = index; i < numbers.size; i++) {
        numbers[i].label = (i < 9) ? (i + 1).to_string () : "";
      }

      var next = list.get_row_at_index (int.min (index, items.size - 1));
      if (next != null) {
        list.select_row (next);
        next.grab_focus ();
      }

      clear_button.sensitive = items.size > 0;
      remove_requested (item);
    }

    private bool on_key_press (Gdk.EventKey event) {
      switch (event.keyval) {
      case Gdk.Key.Escape:
        close_popup ();
        return true;
      case Gdk.Key.Delete:
      case Gdk.Key.KP_Delete:
        remove_selected ();
        return true;
      // Space and ISO_Enter too: GTK's list would activate the row on press
      case Gdk.Key.Return:
      case Gdk.Key.KP_Enter:
      case Gdk.Key.ISO_Enter:
      case Gdk.Key.space:
      case Gdk.Key.KP_Space:
        var row = list.get_selected_row ();
        if (row != null) {
          pending_key = event.hardware_keycode;
          pending_index = row.get_index ();
        }
        return true;
      default:
        break;
      }

      // 1-9 quick pick; Ctrl/Alt/Super combinations are left alone
      var modifiers = Gtk.accelerator_get_default_mod_mask () & ~Gdk.ModifierType.SHIFT_MASK;
      if ((event.state & modifiers) != 0) {
        return false;
      }

      uint digit = 0;
      if (event.keyval >= Gdk.Key.@1 && event.keyval <= Gdk.Key.@9) {
        digit = event.keyval - Gdk.Key.@1 + 1;
      } else if (event.keyval >= Gdk.Key.KP_1 && event.keyval <= Gdk.Key.KP_9) {
        digit = event.keyval - Gdk.Key.KP_1 + 1;
      }

      if (digit > 0) {
        pending_key = event.hardware_keycode;
        pending_index = (int) digit - 1;
        return true;
      }

      if ((event.state & Gdk.ModifierType.SHIFT_MASK) == 0 && is_key (event, Gdk.Key.e)) {
        edit_selected ();
        return true;
      }

      return false;
    }

    private bool on_key_release (Gdk.EventKey event) {
      if (pending_key != 0U && event.hardware_keycode == pending_key) {
        var index = pending_index;
        pending_key = 0U;
        pending_index = -1;
        choose (index);
        return true;
      }

      return false;
    }

    /**
     * Shows the window at the given place within the monitor's work area and
     * gives it the keyboard. The position is set before mapping, so the window
     * manager does not place the window itself.
     *
     * @param dock the dock to open next to, for DOCK_ICON
     * @param item the dock item to open next to, for DOCK_ICON
     */
    public void popup (uint32 event_time, ClippyPlacement placement,
                       DockController? dock = null, DockItem? item = null) {
      var display = get_display ();
      int px, py;
      display.get_default_seat ().get_pointer ().get_position (null, out px, out py);

      // Remember the paste target before taking the focus; the desktop and
      // docks do not count
      Gdk.Rectangle? active_frame = null;
      unowned Wnck.Screen wnck_screen = Plank.get_wnck_screen ();
      wnck_screen.force_update ();
      unowned Wnck.Window? active = wnck_screen.get_active_window ();
      if (active != null) {
        var type = active.get_window_type ();
        if (type != Wnck.WindowType.DESKTOP && type != Wnck.WindowType.DOCK) {
          target_xid = active.get_xid ();
          Gdk.Rectangle frame = Gdk.Rectangle ();
          active.get_geometry (out frame.x, out frame.y, out frame.width, out frame.height);
          // Wnck reports device pixels; GTK places windows in logical ones
          int scale = int.max (1, get_scale_factor ());
          frame.x /= scale;
          frame.y /= scale;
          frame.width /= scale;
          frame.height /= scale;
          if (frame.width > 1 && frame.height > 1) {
            active_frame = frame;
          }
        }
      }

      if (placement == ClippyPlacement.ACTIVE_WINDOW && active_frame == null) {
        placement = ClippyPlacement.SCREEN_CENTER;
      }

      var monitor = (placement == ClippyPlacement.ACTIVE_WINDOW)
        ? display.get_monitor_at_point (active_frame.x + active_frame.width / 2,
                                        active_frame.y + active_frame.height / 2)
        : display.get_monitor_at_point (px, py);
      var area = monitor.get_workarea ();

      scroller.max_content_height = int.max (120, int.min (max_list_height, area.height - CHROME_HEIGHT));
      get_child ().show_all ();

      Gtk.Requisition natural;
      get_preferred_size (null, out natural);
      int width = int.max (natural.width, window_width);
      int height = natural.height;

      int x, y;
      if (placement == ClippyPlacement.DOCK_ICON && dock != null && item != null) {
        // Beside the icon, on the side away from the screen edge, where the
        // dock puts its menus
        var size = Gtk.Requisition ();
        size.width = width;
        size.height = height;
        dock.position_manager.get_menu_position (item, size, out x, out y);
      } else {
        switch (placement) {
        case ClippyPlacement.ACTIVE_WINDOW:
          x = active_frame.x + (active_frame.width - width) / 2;
          y = active_frame.y + (active_frame.height - height) / 2;
          break;
        case ClippyPlacement.SCREEN_CENTER:
          x = area.x + (area.width - width) / 2;
          y = area.y + (area.height - height) / 2;
          break;
        default:
          x = px - width / 2;
          y = py + POINTER_GAP;
          if (y + height > area.y + area.height) {
            y = py - height - POINTER_GAP;
          }
          break;
        }
      }

      x = x.clamp (area.x, int.max (area.x, area.x + area.width - width));
      y = y.clamp (area.y, int.max (area.y, area.y + area.height - height));

      // Kept while rows are removed, so the window does not shrink away from
      // where it was put
      set_size_request (width, height);

      if (placement == ClippyPlacement.DOCK_ICON && dock != null && item != null) {
        record_zone (dock, item, x, y, width, height);
      }

      set_position (Gtk.WindowPosition.NONE);
      move (x, y);

      // A hotkey launch has no event time; without a fresh user time the window
      // manager refuses the focus
      realize ();
      if (get_window () is Gdk.X11.Window) {
        var x11_window = (Gdk.X11.Window) get_window ();
        if (event_time == 0U) {
          event_time = Gdk.X11.get_server_time (x11_window);
        }
        x11_window.set_user_time (event_time);
      }

      show ();

      var first = list.get_row_at_index (0);
      if (first != null) {
        list.select_row (first);
        first.grab_focus ();
      }

      present_with_time (event_time);

      // Without the focus the window would never close: retry once, then close.
      // A modifier still held from the hotkey can leave the keyboard with the
      // window manager, so the tries wait until it is released
      focus_check_id = GLib.Timeout.add (FOCUS_CHECK_DELAY, () => {
        if (is_active) {
          focus_check_id = 0U;
          return false;
        }

        if (ClippyDockItem.modifiers_held ()) {
          return true;
        }

        if (get_window () is Gdk.X11.Window) {
          present_with_time (Gdk.X11.get_server_time ((Gdk.X11.Window) get_window ()));
        }

        focus_check_id = GLib.Timeout.add (FOCUS_CHECK_DELAY, () => {
          focus_check_id = 0U;
          // A running zone watch closes the window once the pointer leaves;
          // a window the window manager never focused, as one that gives
          // the focus only where the pointer is may not, waits the same way
          // while the pointer is on its way to it
          if (!is_active && zone_check_id == 0U) {
            if (pointer_in_zone (true)) {
              watch_zone ();
            } else {
              close_popup ();
            }
          }
          return false;
        });
        return false;
      });
    }

    private void record_zone (DockController dock, DockItem item,
                              int x, int y, int width, int height) {
      unowned PositionManager position_manager = dock.position_manager;
      var origin = position_manager.get_dock_window_region ();

      zone_item = position_manager.get_hover_region_for_element (item);
      zone_item.x += origin.x;
      zone_item.y += origin.y;
      zone_dock = position_manager.get_cursor_region ();
      zone_dock.x += origin.x;
      zone_dock.y += origin.y;
      zone_window = { x, y, width, height };
      zone_position = position_manager.Position;
      has_zone = true;
    }

    // The band between the icon and the window, the icon and the dock, and
    // with with_window the window itself. As the focus goes, the window doesn't
    // count: with the pointer on it, the focus was given away on purpose, by
    // the keyboard say. The watch counts it, since a focus-follows-mouse window
    // manager can wait a moment before giving the focus back to it
    private bool pointer_in_zone (bool with_window = false) {
      if (!has_zone) {
        return false;
      }

      int x, y;
      get_display ().get_default_seat ().get_pointer ().get_position (null, out x, out y);

      var shown = zone_window;
      var icon = zone_item;
      bool across, along;
      switch (zone_position) {
      case Gtk.PositionType.TOP:
        across = y >= icon.y + icon.height && y < shown.y;
        along = x >= int.min (shown.x, icon.x) && x < int.max (shown.x + shown.width, icon.x + icon.width);
        break;
      case Gtk.PositionType.LEFT:
        across = x >= icon.x + icon.width && x < shown.x;
        along = y >= int.min (shown.y, icon.y) && y < int.max (shown.y + shown.height, icon.y + icon.height);
        break;
      case Gtk.PositionType.RIGHT:
        across = x >= shown.x + shown.width && x < icon.x;
        along = y >= int.min (shown.y, icon.y) && y < int.max (shown.y + shown.height, icon.y + icon.height);
        break;
      default:
        across = y >= shown.y + shown.height && y < icon.y;
        along = x >= int.min (shown.x, icon.x) && x < int.max (shown.x + shown.width, icon.x + icon.width);
        break;
      }

      return (across && along) || contains (zone_item, x, y) || contains (zone_dock, x, y)
             || (with_window && contains (zone_window, x, y));
    }

    private static bool contains (Gdk.Rectangle rect, int x, int y) {
      return x >= rect.x && x < rect.x + rect.width && y >= rect.y && y < rect.y + rect.height;
    }

    // Checks until the focus comes back, or closes once the pointer leaves
    // the zone without it
    private void watch_zone () {
      if (zone_check_id > 0U) {
        return;
      }

      zone_check_id = GLib.Timeout.add (ZONE_CHECK_INTERVAL, () => {
        if (is_active) {
          zone_check_id = 0U;
          return false;
        }

        if (pointer_in_zone (true)) {
          return true;
        }

        zone_check_id = 0U;
        close_on_focus_loss ();
        return false;
      });
    }

    private void stop_zone_watch () {
      if (zone_check_id > 0U) {
        GLib.Source.remove (zone_check_id);
        zone_check_id = 0U;
      }
    }

    private void close_on_focus_loss () {
      closed_by_focus_loss = true;
      close_popup ();
    }

    private void close_popup () {
      if (closing) {
        return;
      }

      closing = true;
      destroy ();
    }
  }
}
