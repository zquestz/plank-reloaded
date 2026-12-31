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

using Plank;

namespace Docky {
  /**
   * The user's favorite applications, in the order they were added. Every
   * dock's launchpad shares them, also in another process, through a file
   * with a desktop file ID on each line.
   */
  class LaunchpadFavorites : GLib.Object {
    Gee.ArrayList<string> ids = new Gee.ArrayList<string> ();
    GLib.File file;
    // Whether the file could be read, or there is none yet
    bool readable = true;

    construct {
      file = Paths.AppConfigFolder.get_child ("launchpad-favorites");
    }

    /**
     * Reads the file again, as another dock may have changed it.
     *
     * @return whether the favorites are others than before
     */
    public bool load () {
      var loaded = new Gee.ArrayList<string> ();
      try {
        string contents;
        GLib.FileUtils.get_contents (file.get_path (), out contents);
        foreach (unowned string line in contents.split ("\n"))
          if (line.strip () != "" && !(line.strip () in loaded))
            loaded.add (line.strip ());
        readable = true;
      } catch (GLib.FileError e) {
        readable = (e is GLib.FileError.NOENT);
        if (!readable) {
          warning ("Launchpad: could not read the favorites: %s", e.message);
          return false;
        }
      }

      var changed = (string.joinv ("\n", loaded.to_array ()) != string.joinv ("\n", ids.to_array ()));
      ids = loaded;

      return changed;
    }

    /**
     * @return the application's place among the favorites, or -1
     */
    public int index_of (GLib.AppInfo info) {
      return ids.index_of (info.get_id () ?? "");
    }

    public void toggle (GLib.AppInfo info) {
      unowned string? id = info.get_id ();
      if (id == null)
        return;

      load ();
      // Saving would replace favorites that are there, but can't be read now
      if (!readable)
        return;

      if (!ids.remove (id))
        ids.add (id);

      try {
        GLib.FileUtils.set_contents (file.get_path (), string.joinv ("\n", ids.to_array ()) + "\n");
      } catch (GLib.FileError e) {
        warning ("Launchpad: could not save the favorites: %s", e.message);
      }
    }
  }

  /**
   * The applications used last, the latest first, however they were started.
   * Every process follows them by itself, and the file only carries them over
   * to the next session.
   */
  class LaunchpadRecents : GLib.Object {
    // More than show, as some may have been uninstalled
    const int MAX = 20;
    const uint SAVE_DELAY = 30;

    Gee.ArrayList<string> files = new Gee.ArrayList<string> ();
    GLib.File file;
    uint save_timer_id = 0U;

    construct {
      file = Paths.AppConfigFolder.get_child ("launchpad-recent");

      try {
        string contents;
        GLib.FileUtils.get_contents (file.get_path (), out contents);
        foreach (unowned string line in contents.split ("\n"))
          if (line != "" && !(line in files))
            files.add (line);
      } catch (GLib.FileError e) {
        if (!(e is GLib.FileError.NOENT))
          warning ("Launchpad: could not read the last applications: %s", e.message);
      }

      Bamf.Matcher.get_default ().active_application_changed.connect (active_changed);
    }

    /**
     * Stops recording, and saves what waits to be saved.
     */
    public void stop () {
      Bamf.Matcher.get_default ().active_application_changed.disconnect (active_changed);
      flush ();
    }

    /**
     * Saves what waits to be saved, at once.
     */
    public void flush () {
      if (save_timer_id > 0U) {
        GLib.Source.remove (save_timer_id);
        save ();
      }
    }

    // Either is null while no application is active
    void active_changed (Bamf.Application? old_app, Bamf.Application? new_app) {
      unowned string? desktop_file = (new_app != null ? new_app.get_desktop_file () : null);
      if (desktop_file == null || desktop_file == "" || (!files.is_empty && files[0] == desktop_file))
        return;
      // The launchpad is a window of Plank's own
      if (desktop_file.has_suffix ("/net.launchpad.plank.desktop"))
        return;

      files.remove (desktop_file);
      files.insert (0, desktop_file);
      while (files.size > MAX)
        files.remove_at (files.size - 1);

      // Not at every switch between two windows
      if (save_timer_id == 0U)
        save_timer_id = GLib.Timeout.add_seconds (SAVE_DELAY, save);
    }

    bool save () {
      save_timer_id = 0U;
      try {
        GLib.FileUtils.set_contents (file.get_path (), string.joinv ("\n", files.to_array ()) + "\n");
      } catch (GLib.FileError e) {
        warning ("Launchpad: could not save the last applications: %s", e.message);
      }

      return GLib.Source.REMOVE;
    }

    /**
     * @param count how many to return at most
     * @return the applications used last that are still there
     */
    public Gee.List<GLib.DesktopAppInfo> get_latest (int count) {
      var infos = new Gee.ArrayList<GLib.DesktopAppInfo> ();
      foreach (var path in files) {
        if (infos.size >= count)
          break;
        var info = new GLib.DesktopAppInfo.from_filename (path);
        if (info != null && info.should_show ())
          infos.add (info);
      }

      return infos;
    }
  }

  /**
   * One application in the launchpad grid.
   */
  class LaunchpadTile : Gtk.FlowBoxChild {
    public GLib.DesktopAppInfo info { get; construct; }
    // The menu folder the application is in, as the launchpad's groups count
    public int group { get; private set; }
    // How well it matches the search, worked out once for each change of it
    // rather than at every comparison of the sort; -1 when it doesn't
    public int search_rank = -1;
    // The name as the sort compares it, worked out once
    public string sort_key;

    // The name as shown, and all the text a search looks through
    string name_key;
    string search_key;

    public LaunchpadTile (GLib.DesktopAppInfo info, int group, int icon_size) {
      GLib.Object (info: info);

      this.group = group;
      sort_key = info.get_display_name ().collate_key ();
      name_key = info.get_display_name ().down ();

      // The untranslated name too, so "files" finds the file manager in any
      // language, and the command, which is often what one remembers
      var parts = new GLib.StringBuilder (name_key);
      string?[] others = { info.get_string ("Name"), info.get_generic_name (), info.get_executable () };
      foreach (unowned string? other in others)
        if (other != null)
          parts.append ("\n").append (GLib.Path.get_basename (other).down ());
      foreach (unowned string keyword in info.get_keywords ())
        parts.append ("\n").append (keyword.down ());
      search_key = parts.str;

      var image = new Gtk.Image ();
      var icon = info.get_icon ();
      if (icon != null)
        image.set_from_gicon (icon, Gtk.IconSize.DIALOG);
      else
        image.set_from_icon_name ("application-x-executable", Gtk.IconSize.DIALOG);
      image.pixel_size = icon_size;

      var label = new Gtk.Label (info.get_display_name ());
      label.ellipsize = Pango.EllipsizeMode.END;
      label.max_width_chars = 14;
      label.width_chars = 14;
      label.justify = Gtk.Justification.CENTER;

      var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
      box.margin = 10;
      box.pack_start (image, false, false, 0);
      box.pack_start (label, false, false, 0);
      add (box);
      tooltip_text = info.get_description ();
    }

    /**
     * How well the application matches a search, the lower the better.
     *
     * @param searches the search as typed and in the other keyboard layouts
     * @return the rank, or -1 when it doesn't match
     */
    public int rank (Gee.List<string> searches) {
      var best = -1;
      foreach (var search in searches) {
        var all = true;
        foreach (unowned string word in search.split (" "))
          all = all && search_key.contains (word);
        if (!all)
          continue;

        int rank;
        if (name_key.has_prefix (search))
          rank = 0;
        else if (name_key.contains (" " + search))
          rank = 1;
        else if (name_key.contains (search))
          rank = 2;
        else
          rank = 3;
        best = (best < 0 ? rank : int.min (best, rank));
      }

      return best;
    }
  }

  /**
   * A group's card: its first applications as large icons, and the others as
   * small ones in the last place, which opens the whole group.
   */
  class LaunchpadCard : Gtk.FlowBoxChild {
    const int LARGE_SIZE = 64;
    const int SMALL_SIZE = 28;

    public signal void launched (GLib.DesktopAppInfo info);
    public signal void opened ();
    public signal void menu_requested (GLib.DesktopAppInfo info, Gdk.EventButton event);

    public LaunchpadCard (string name, Gee.List<LaunchpadTile> tiles) {
      can_focus = false;

      var grid = new Gtk.Grid ();
      grid.row_homogeneous = true;
      grid.column_homogeneous = true;
      grid.row_spacing = 6;
      grid.column_spacing = 6;
      grid.get_style_context ().add_class ("card");

      var large = (tiles.size > 4 ? 3 : tiles.size);
      for (var i = 0; i < large; i++) {
        var info = tiles[i].info;
        var button = create_button (create_image (info, LARGE_SIZE), info.get_display_name ());
        button.clicked.connect (() => launched (info));
        button.button_press_event.connect ((event) => {
          if (event.button != Gdk.BUTTON_SECONDARY)
            return Gdk.EVENT_PROPAGATE;
          menu_requested (info, event);
          return Gdk.EVENT_STOP;
        });
        grid.attach (button, i % 2, i / 2);
      }

      if (tiles.is_empty) {
        var hint = new Gtk.Label (_("Right-click an application to add it here"));
        hint.wrap = true;
        hint.justify = Gtk.Justification.CENTER;
        hint.max_width_chars = 16;
        hint.width_chars = 16;
        hint.set_size_request (2 * (LARGE_SIZE + 20) + 6, 2 * (LARGE_SIZE + 20) + 6);
        hint.get_style_context ().add_class ("hint");
        grid.attach (hint, 0, 0, 2, 2);
      } else if (large < tiles.size) {
        var more = new Gtk.Grid ();
        more.row_spacing = more.column_spacing = 6;
        more.halign = more.valign = Gtk.Align.CENTER;
        for (var i = large; i < int.min (tiles.size, large + 4); i++)
          more.attach (create_image (tiles[i].info, SMALL_SIZE), (i - large) % 2, (i - large) / 2);

        var button = create_button (more, name);
        button.clicked.connect (() => opened ());
        grid.attach (button, 1, 1);
      } else {
        // Keeps the places of the icons that are missing
        for (var i = large; i < 4; i++) {
          var empty = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
          empty.set_size_request (LARGE_SIZE + 20, LARGE_SIZE + 20);
          grid.attach (empty, i % 2, i / 2);
        }
      }

      var title = new Gtk.Button.with_label (name);
      title.relief = Gtk.ReliefStyle.NONE;
      title.halign = Gtk.Align.CENTER;
      title.get_style_context ().add_class ("card-title");
      title.clicked.connect (() => opened ());

      var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
      box.halign = Gtk.Align.CENTER;
      box.valign = Gtk.Align.START;
      box.add (grid);
      box.add (title);
      add (box);
    }

    public static Gtk.Image create_image (GLib.DesktopAppInfo info, int size) {
      var image = new Gtk.Image.from_gicon (info.get_icon () ?? new GLib.ThemedIcon ("application-x-executable"),
                                            Gtk.IconSize.DIALOG);
      image.pixel_size = size;

      return image;
    }

    static Gtk.Button create_button (Gtk.Widget child, string name) {
      var button = new Gtk.Button ();
      button.add (child);
      button.relief = Gtk.ReliefStyle.NONE;
      button.set_size_request (LARGE_SIZE + 20, LARGE_SIZE + 20);
      button.tooltip_text = name;
      button.get_accessible ().set_name (name);

      return button;
    }
  }

  /**
   * A full-screen grid of the installed applications with a search entry,
   * shown on the monitor the pointer is on.
   */
  public class LaunchpadWindow : Gtk.Window {
    const int ICON_SIZE = 72;
    // The first group is the user's favorites, and the menu's folders follow
    const int FAVORITES = 0;
    const string APPLICATIONS_MENU = "applications.menu";
    const string CINNAMON_APPLICATIONS_MENU = "cinnamon-applications.menu";
    const string MATE_APPLICATIONS_MENU = "mate-applications.menu";
    // The desktop is blurred this many times smaller, which is most of the
    // blur by itself and leaves few pixels to work on
    const int BLUR_SHRINK = 8;
    const int BLUR_RADIUS = 5;
    // The edge pixels are repeated this far around the picture, or the blur
    // would take in the emptiness past them and darken the edges
    const int BLUR_MARGIN = 3 * BLUR_RADIUS;
    const uint FOCUS_DELAY = 150;
    const int RECENTS = 5;
    const int RECENT_SIZE = 32;
    // The names' shadows have no blur, which GTK would draw apart for each
    // name at every redraw
    const string CSS = """
      .plank-launchpad flowboxchild { border-radius: 14px; color: white; padding: 0; }
      .plank-launchpad flowboxchild:hover, .plank-launchpad flowboxchild:focus,
      .plank-launchpad flowboxchild.first-match { background-color: alpha(white, 0.16); outline: none; }
      .plank-launchpad flowboxchild label { color: white; text-shadow: 0 1px 0 alpha(black, 0.6); }
      .plank-launchpad .hint { color: alpha(white, 0.6); }
      .plank-launchpad .nothing-found { color: alpha(white, 0.7); font-size: 130%; }
      .plank-launchpad scrolledwindow, .plank-launchpad viewport, .plank-launchpad flowbox { background: transparent; }
      .plank-launchpad entry { border-radius: 10px; min-height: 34px; caret-color: white; box-shadow: none;
        background-color: alpha(white, 0.14); background-image: none; color: white; border: 1px solid alpha(white, 0.25); }
      .plank-launchpad entry image { color: alpha(white, 0.7); }
      .plank-launchpad button { color: white; background: none; border: none; box-shadow: none; text-shadow: none;
        -gtk-icon-shadow: none; border-radius: 14px; padding: 4px; }
      .plank-launchpad button:hover, .plank-launchpad button:focus, .plank-launchpad button:checked {
        background-color: alpha(white, 0.16); outline: none; }
      .plank-launchpad button.card-title, .plank-launchpad button.group-title { padding: 4px 14px; }
      .plank-launchpad button.group-title { font-size: 140%; font-weight: 600; }
      .plank-launchpad .card { background-color: alpha(white, 0.09); border-radius: 26px; padding: 12px; }
      .plank-launchpad popover, .plank-launchpad popover label { color: white; }
      .plank-launchpad popover { background-color: #2b2d34; }
      .plank-launchpad flowboxchild.card-place:hover { background: none; }
    """;

    Gtk.SearchEntry entry;
    Gtk.FlowBox flow;
    Gtk.FlowBox cards;
    Gtk.Stack stack;
    Gtk.Button group_title;
    Gtk.Label group_name;
    Gtk.SizeGroup sides;
    Gtk.Label nothing;
    Gtk.ScrolledWindow scrolled;
    Gtk.Popover popover;
    GLib.AppInfoMonitor monitor;
    // The desktop's applications menu, whose folders are the groups
    GMenu.Tree menu_tree;
    // The groups' names, by the index the tiles carry
    Gee.ArrayList<string> group_names = new Gee.ArrayList<string> ();
    // The search as typed and in the other keyboard layouts; empty for none
    Gee.ArrayList<string> searches = new Gee.ArrayList<string> ();
    LaunchpadTile? first_match = null;
    // An input method is composing text, which isn't in the entry's text yet
    bool composing = false;
    // The group whose applications show, or -1 for none
    int open_group = -1;
    bool stale = true;

    /**
     * Whether applications show in groups until one searches.
     */
    public bool grouped { get; set; default = false; }

    /**
     * How much of the desktop shows through, in percent.
     */
    public int transparency { get; set; default = 25; }

    // The same while the slider is being moved
    int shown_transparency = 25;
    // The blurred desktop, small, taken as the launchpad opens, and how much
    // larger it is drawn
    Surface? blurred = null;
    double blurred_scale_x = 1.0;
    double blurred_scale_y = 1.0;
    // The blurred desktop at full size with the dark layer over it, drawn
    // once, as the window is drawn again at every hover
    Cairo.Surface? background = null;
    Gtk.FlowBoxChild? hovered = null;
    uint focus_timer_id = 0U;
    LaunchpadFavorites favorites = new LaunchpadFavorites ();
    // Recorded by the service from the moment it starts, before the
    // launchpad is first shown
    LaunchpadRecents recents;
    Gtk.Box recents_box;
    // The files of the applications the recents show, one on each line
    string recents_shown = "";
    Gtk.Menu? menu = null;
    // Added to the screen once for all the launchpads a process makes
    static Gtk.CssProvider? css_provider = null;

    internal LaunchpadWindow (LaunchpadRecents recents) {
      GLib.Object (type: Gtk.WindowType.TOPLEVEL);
      this.recents = recents;
    }

    construct {
      title = _("Launchpad");
      role = "launchpad";
      decorated = false;
      skip_taskbar_hint = true;
      skip_pager_hint = true;
      app_paintable = true;
      set_keep_above (true);

      unowned Gdk.Screen screen = get_screen ();
      set_visual (screen.get_rgba_visual () ?? screen.get_system_visual ());
      get_style_context ().add_class ("plank-launchpad");

      // A launchpad made again, after the docklet was taken off every dock
      // and put back, shares the one style
      if (css_provider == null) {
        css_provider = new Gtk.CssProvider ();
        try {
          css_provider.load_from_data (CSS, -1);
          Gtk.StyleContext.add_provider_for_screen (screen, css_provider, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION);
        } catch (Error e) {
          warning ("Launchpad style: %s", e.message);
        }
      }

      entry = new Gtk.SearchEntry ();
      entry.halign = Gtk.Align.CENTER;
      entry.width_request = 340;
      // Not search_changed, which waits: Enter right after typing would
      // launch the match for what was typed before
      entry.changed.connect (search_changed);
      entry.preedit_changed.connect ((preedit) => composing = (preedit != ""));
      entry.activate.connect (() => {
        if (first_match != null)
          launch (first_match.info);
      });

      flow = new Gtk.FlowBox ();
      flow.homogeneous = true;
      flow.valign = Gtk.Align.START;
      flow.halign = Gtk.Align.CENTER;
      flow.min_children_per_line = 4;
      flow.max_children_per_line = 8;
      flow.row_spacing = 14;
      flow.column_spacing = 14;
      flow.selection_mode = Gtk.SelectionMode.NONE;
      flow.activate_on_single_click = true;
      flow.set_filter_func ((child) => {
        unowned LaunchpadTile tile = (LaunchpadTile) child;
        if (!searches.is_empty)
          return tile.search_rank >= 0;
        if (open_group == FAVORITES)
          return favorites.index_of (tile.info) >= 0;
        return open_group < 0 || tile.group == open_group;
      });
      flow.set_sort_func (compare_tiles);
      flow.child_activated.connect ((child) => launch (((LaunchpadTile) child).info));

      // A flow box doesn't tell its children that the pointer is on them
      flow.add_events (Gdk.EventMask.POINTER_MOTION_MASK | Gdk.EventMask.LEAVE_NOTIFY_MASK);
      flow.motion_notify_event.connect ((event) => {
        set_hovered (flow.get_child_at_pos ((int) event.x, (int) event.y));
        return Gdk.EVENT_PROPAGATE;
      });
      flow.leave_notify_event.connect ((event) => {
        set_hovered (null);
        return Gdk.EVENT_PROPAGATE;
      });

      cards = new Gtk.FlowBox ();
      cards.homogeneous = true;
      cards.valign = Gtk.Align.START;
      cards.halign = Gtk.Align.CENTER;
      cards.min_children_per_line = 3;
      cards.max_children_per_line = 6;
      cards.row_spacing = 20;
      cards.column_spacing = 28;
      cards.selection_mode = Gtk.SelectionMode.NONE;

      nothing = new Gtk.Label (_("No applications found"));
      nothing.get_style_context ().add_class ("nothing-found");
      nothing.valign = Gtk.Align.START;
      nothing.no_show_all = true;

      // Drawn, as icon themes have it too thin for the name's bold text
      var back = new Gtk.DrawingArea ();
      back.set_size_request (9, 15);
      back.valign = Gtk.Align.CENTER;
      back.draw.connect ((cr) => {
        var rtl = (back.get_direction () == Gtk.TextDirection.RTL);
        cr.set_source_rgb (1.0, 1.0, 1.0);
        cr.set_line_width (2.4);
        cr.set_line_cap (Cairo.LineCap.ROUND);
        cr.set_line_join (Cairo.LineJoin.ROUND);
        cr.move_to (rtl ? 1.5 : 7.1, 2.3);
        cr.line_to (rtl ? 7.1 : 1.5, 8.0);
        cr.line_to (rtl ? 1.5 : 7.1, 13.7);
        cr.stroke ();
        return Gdk.EVENT_PROPAGATE;
      });
      group_name = new Gtk.Label (null);
      group_name.valign = Gtk.Align.CENTER;
      var title_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
      title_box.add (back);
      title_box.add (group_name);
      title_box.show_all ();

      group_title = new Gtk.Button ();
      group_title.add (title_box);
      group_title.relief = Gtk.ReliefStyle.NONE;
      group_title.valign = Gtk.Align.CENTER;
      group_title.get_style_context ().add_class ("group-title");
      group_title.clicked.connect (() => show_group (-1));

      stack = new Gtk.Stack ();
      stack.vhomogeneous = false;
      // At once, as a fade draws both full-screen views at every frame
      stack.transition_type = Gtk.StackTransitionType.NONE;
      stack.add_named (flow, "all");
      stack.add_named (cards, "groups");

      var switcher = new Gtk.ToggleButton ();
      switcher.image = new Gtk.Image.from_icon_name ("view-grid-symbolic", Gtk.IconSize.BUTTON);
      switcher.tooltip_text = _("Group by Category");
      switcher.set_size_request (36, 36);
      switcher.can_focus = false;
      bind_property ("grouped", switcher, "active", GLib.BindingFlags.BIDIRECTIONAL | GLib.BindingFlags.SYNC_CREATE);
      notify["grouped"].connect (() => show_group (-1));

      var search = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
      // Its own height, however tall the name beside it is
      search.valign = Gtk.Align.CENTER;
      search.add (entry);
      search.add (switcher);
      search.add (create_transparency_button ());

      // The group's name goes before the search, so nothing moves as one
      // enters a group and leaves it. An empty place as wide on the other
      // side keeps the search in the middle
      var top = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 18);
      var left = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
      var right = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
      left.pack_end (group_title, false, false, 0);

      // The applications used last follow the search, as wide as they are
      // in either view
      recents_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
      recents_box.homogeneous = true;
      recents_box.halign = Gtk.Align.START;
      recents_box.valign = Gtk.Align.CENTER;
      right.add (recents_box);
      left.hexpand = right.hexpand = true;
      sides = new Gtk.SizeGroup (Gtk.SizeGroupMode.HORIZONTAL);
      sides.add_widget (left);
      sides.add_widget (right);

      top.pack_start (left, true, true, 0);
      top.pack_start (search, false, false, 0);
      top.pack_start (right, true, true, 0);

      scrolled = new Gtk.ScrolledWindow (null, null);
      scrolled.hscrollbar_policy = Gtk.PolicyType.NEVER;
      scrolled.add (stack);
      // Keyboard focus scrolls the tile or card it moves to into view
      flow.set_vadjustment (scrolled.vadjustment);
      cards.set_vadjustment (scrolled.vadjustment);

      var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 28);
      box.margin_top = 60;
      box.margin_bottom = 60;
      box.margin_start = 80;
      box.margin_end = 80;
      box.pack_start (top, false, false, 0);
      box.pack_start (nothing, false, false, 0);
      box.pack_start (scrolled, true, true, 0);
      add (box);
      box.show_all ();

      add_events (Gdk.EventMask.BUTTON_PRESS_MASK | Gdk.EventMask.KEY_PRESS_MASK);
      focus_out_event.connect (() => {
        // Not for the focus a hide takes away
        if (visible && focus_timer_id == 0U)
          focus_timer_id = Gdk.threads_add_timeout (FOCUS_DELAY, check_focus);
        return Gdk.EVENT_PROPAGATE;
      });
      delete_event.connect (hide_on_delete);
      // However the launchpad closes, an open slider goes first: it holds all
      // the input of the process, and would keep it from the dock too
      hide.connect (() => {
        close_popover ();
        if (menu != null)
          menu.popdown ();
        // The focus left with the launchpad: a check still waiting would
        // close it again if it were shown at once
        cancel_focus_check ();
        // Text left half composed would keep Escape to itself the next time
        entry.reset_im_context ();
        composing = false;
        set_hovered (null);
        blurred = null;
        background = null;
      });

      monitor = GLib.AppInfoMonitor.get ();
      monitor.changed.connect (applications_changed);

      // The menu the desktop shows, as the Applications docklet reads it
      var menu_name = APPLICATIONS_MENU;
      switch (environment_session_desktop ()) {
      case XdgSessionDesktop.CINNAMON:
        menu_name = CINNAMON_APPLICATIONS_MENU;
        break;
      case XdgSessionDesktop.MATE:
        menu_name = MATE_APPLICATIONS_MENU;
        break;
      default:
        break;
      }
      menu_tree = new GMenu.Tree (menu_name, GMenu.TreeFlags.SORT_DISPLAY_NAME);
      menu_tree.changed.connect (applications_changed);
    }

    void applications_changed () {
      stale = true;
    }

    /**
     * Stops what goes on while the launchpad is closed, before it is
     * destroyed: watching the installed applications.
     */
    public void shut_down () {
      monitor.changed.disconnect (applications_changed);
      menu_tree.changed.disconnect (applications_changed);
      cancel_focus_check ();
    }

    void cancel_focus_check () {
      if (focus_timer_id > 0U) {
        GLib.Source.remove (focus_timer_id);
        focus_timer_id = 0U;
      }
    }

    // At once, without the fading that would outlast the window
    bool close_popover () {
      if (!popover.visible)
        return false;

      popover.hide ();
      return true;
    }

    void set_hovered (Gtk.FlowBoxChild? child) {
      if (child == hovered)
        return;

      if (hovered != null)
        hovered.unset_state_flags (Gtk.StateFlags.PRELIGHT);
      hovered = child;
      if (hovered != null)
        hovered.set_state_flags (Gtk.StateFlags.PRELIGHT, false);
    }

    // A button with a slider for how much of the desktop shows through
    Gtk.Widget create_transparency_button () {
      var scale = new Gtk.Scale.with_range (Gtk.Orientation.HORIZONTAL, 0,
                                            LaunchpadPreferences.MAX_TRANSPARENCY, 1);
      scale.set_size_request (220, -1);
      scale.value_pos = Gtk.PositionType.RIGHT;
      scale.format_value.connect ((value) => "%.0f%%".printf (value));
      scale.value_changed.connect (() => {
        shown_transparency = (int) scale.get_value ();
        paint_background ();
        queue_draw ();
      });

      var label = new Gtk.Label (_("Transparency"));
      label.xalign = 0.0f;
      var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
      box.margin = 12;
      box.add (label);
      box.add (scale);
      box.show_all ();

      var button = new Gtk.MenuButton ();
      button.image = new Gtk.Image.from_icon_name ("display-brightness-symbolic", Gtk.IconSize.BUTTON);
      button.tooltip_text = _("Transparency");
      button.set_size_request (36, 36);
      button.can_focus = false;

      popover = new Gtk.Popover (button);
      popover.add (box);
      button.popover = popover;
      popover.show.connect (() => scale.set_value (transparency));
      // Kept once chosen, not at every step of the slider
      popover.closed.connect (() => {
        transparency = shown_transparency;
        entry.grab_focus_without_selecting ();
      });

      notify["transparency"].connect (() => {
        shown_transparency = transparency.clamp (0, LaunchpadPreferences.MAX_TRANSPARENCY);
        paint_background ();
        queue_draw ();
      });

      return button;
    }

    // Shows one group's applications, or with -1 the groups or all of them
    void show_group (int group) {
      open_group = group;
      if (group >= 0)
        group_name.label = group_names[group];

      // The tiles move, so the one under the pointer is another
      set_hovered (null);
      update_view ();
      flow.invalidate_filter ();
      flow.invalidate_sort ();
      scrolled.vadjustment.value = 0;
      if (visible)
        entry.grab_focus_without_selecting ();
    }

    // A search always goes through all the applications
    void update_view () {
      var searching = !searches.is_empty;
      stack.visible_child_name = (grouped && open_group < 0 && !searching ? "groups" : "all");
      // Out of sight, but still taking its place, so the row keeps its height
      var named = (open_group >= 0 && !searching);
      group_title.opacity = (named ? 1.0 : 0.0);
      group_title.sensitive = named;
      nothing.visible = (searching && first_match == null);
    }

    int compare_tiles (Gtk.FlowBoxChild a, Gtk.FlowBoxChild b) {
      unowned LaunchpadTile x = (LaunchpadTile) a, y = (LaunchpadTile) b;
      if (!searches.is_empty) {
        var diff = x.search_rank - y.search_rank;
        if (diff != 0)
          return diff;
      } else if (open_group == FAVORITES) {
        return favorites.index_of (x.info) - favorites.index_of (y.info);
      }

      return strcmp (x.sort_key, y.sort_key);
    }

    // The tiles are kept between showings, as loading every icon takes a
    // moment, and made anew once applications came or went
    void reload () {
      var favorites_changed = favorites.load ();

      if (stale) {
        stale = false;
        set_hovered (null);
        flow.foreach ((child) => child.destroy ());
        load_applications ();
      } else if (!favorites_changed) {
        return;
      }

      create_cards ();
      stack.show_all ();
    }

    // The applications of the desktop's menu, in groups by its top folders,
    // which it names in the user's language. Those not in a folder go under
    // Other, and so do all of them without a menu to read
    void load_applications () {
      group_names.clear ();
      group_names.add (_("Favorites"));

      var added = new Gee.HashSet<string> ();
      var loose = new Gee.ArrayList<GLib.DesktopAppInfo> ();
      GMenu.TreeDirectory? root = null;
      try {
        if (menu_tree.load_sync ())
          root = menu_tree.get_root_directory ();
      } catch (Error e) {
        warning ("Launchpad: could not read the applications menu: %s", e.message);
      }

      if (root != null) {
        var iter = root.iter ();
        GMenu.TreeItemType type;
        while ((type = iter.next ()) != GMenu.TreeItemType.INVALID) {
          if (type == GMenu.TreeItemType.DIRECTORY) {
            var folder = iter.get_directory ();
            var name = folder.get_name () ?? _("Other");

            // The folder's index, given only if it shows any application
            if (add_folder (folder, group_names.size, added) > 0)
              group_names.add (name);
          } else if (type == GMenu.TreeItemType.ENTRY) {
            var info = iter.get_entry ().get_app_info ();
            if (info != null)
              loose.add (info);
          }
        }
      }

      if (added.is_empty && loose.is_empty) {
        foreach (var info in GLib.AppInfo.get_all ()) {
          var desktop_info = (info as GLib.DesktopAppInfo);
          if (desktop_info != null)
            loose.add (desktop_info);
        }
      }

      var other = group_names.size;
      var others = 0;
      foreach (var info in loose)
        if (add_tile (info, other, added))
          others++;
      if (others > 0)
        group_names.add (_("Other"));
    }

    // Adds a folder's applications, those in its subfolders too, to a group,
    // and returns how many it added
    int add_folder (GMenu.TreeDirectory folder, int group, Gee.Set<string> added) {
      var count = 0;
      var iter = folder.iter ();
      GMenu.TreeItemType type;
      while ((type = iter.next ()) != GMenu.TreeItemType.INVALID) {
        if (type == GMenu.TreeItemType.DIRECTORY) {
          count += add_folder (iter.get_directory (), group, added);
        } else if (type == GMenu.TreeItemType.ENTRY) {
          var info = iter.get_entry ().get_app_info ();
          if (info != null && add_tile (info, group, added))
            count++;
        }
      }

      return count;
    }

    // An application listed twice goes in the first group that lists it
    bool add_tile (GLib.DesktopAppInfo info, int group, Gee.Set<string> added) {
      unowned string? id = info.get_id ();
      if (!info.should_show () || id == null || !added.add (id))
        return false;

      flow.add (new LaunchpadTile (info, group, ICON_SIZE));
      return true;
    }

    void create_cards () {
      cards.foreach ((child) => child.destroy ());

      var groups = new Gee.ArrayList<Gee.ArrayList<LaunchpadTile>> ();
      for (var i = 0; i < group_names.size; i++)
        groups.add (new Gee.ArrayList<LaunchpadTile> ());

      foreach (unowned Gtk.Widget child in flow.get_children ()) {
        unowned LaunchpadTile tile = (LaunchpadTile) child;
        groups[tile.group].add (tile);
        if (favorites.index_of (tile.info) >= 0)
          groups[FAVORITES].add (tile);
      }

      for (var i = 0; i < groups.size; i++) {
        // The favorites' card shows how to add them while there are none
        if (groups[i].is_empty && i != FAVORITES)
          continue;

        var group = i;
        if (group == FAVORITES)
          groups[i].sort ((a, b) => favorites.index_of (a.info) - favorites.index_of (b.info));
        else
          groups[i].sort ((a, b) => strcmp (a.sort_key, b.sort_key));

        var card = new LaunchpadCard (group_names[i], groups[i]);
        card.get_style_context ().add_class ("card-place");
        card.launched.connect (launch);
        card.opened.connect (() => show_group (group));
        card.menu_requested.connect (show_app_menu);
        cards.add (card);
      }
    }

    // Made anew only when other applications were used since the last time
    void update_recents () {
      var latest = recents.get_latest (RECENTS);
      var files = new GLib.StringBuilder ();
      foreach (var info in latest)
        files.append (info.get_filename ()).append_c ('\n');
      if (files.str == recents_shown)
        return;
      recents_shown = files.str;

      recents_box.foreach ((child) => child.destroy ());

      foreach (var info in latest) {
        var button = new Gtk.Button ();
        button.add (LaunchpadCard.create_image (info, RECENT_SIZE));
        button.relief = Gtk.ReliefStyle.NONE;
        button.halign = Gtk.Align.CENTER;
        button.can_focus = false;
        button.tooltip_text = info.get_display_name ();
        button.get_accessible ().set_name (info.get_display_name ());
        button.clicked.connect (() => launch (info));
        button.button_press_event.connect ((event) => {
          if (event.button != Gdk.BUTTON_SECONDARY)
            return Gdk.EVENT_PROPAGATE;
          show_app_menu (info, event);
          return Gdk.EVENT_STOP;
        });
        recents_box.add (button);
      }
      recents_box.show_all ();
    }

    // The application's own actions, such as a new private window, then
    // whether it is a favorite. Favorites only show in groups, so that choice
    // is left out without them
    void show_app_menu (GLib.DesktopAppInfo info, Gdk.EventButton event) {
      unowned string[] actions = info.list_actions ();
      if (actions.length == 0 && !grouped)
        return;

      // An attached menu lives as long as the window, so the last one goes
      if (menu != null)
        menu.destroy ();
      menu = new Gtk.Menu ();
      menu.attach_to_widget (this, null);

      foreach (unowned string action in actions) {
        // Its own copy, as the closure outlives the loop
        var name = action;
        var action_item = new Gtk.MenuItem.with_label (info.get_action_name (name));
        action_item.activate.connect (() => {
          hide ();
          info.launch_action (name, get_display ().get_app_launch_context ());
        });
        menu.add (action_item);
      }

      if (grouped) {
        if (actions.length > 0)
          menu.add (new Gtk.SeparatorMenuItem ());

        var item = new Gtk.MenuItem.with_label (favorites.index_of (info) >= 0 ? _("Remove from Favorites")
                                                                               : _("Add to Favorites"));
        item.activate.connect (() => {
          favorites.toggle (info);
          create_cards ();
          cards.show_all ();
          flow.invalidate_filter ();
          flow.invalidate_sort ();
        });
        menu.add (item);
      }

      menu.show_all ();
      menu.popup_at_pointer (event);
    }

    void search_changed () {
      searches.clear ();

      var text = entry.text.strip ().down ();
      if (text != "") {
        searches.add (text);
        add_other_layouts (text);
      }

      foreach (unowned Gtk.Widget child in flow.get_children ()) {
        unowned LaunchpadTile tile = (LaunchpadTile) child;
        tile.search_rank = (searches.is_empty ? -1 : tile.rank (searches));
      }

      // The tiles move, so the one under the pointer is another
      set_hovered (null);

      flow.invalidate_filter ();
      flow.invalidate_sort ();
      scrolled.vadjustment.value = 0;

      if (first_match != null)
        first_match.get_style_context ().remove_class ("first-match");
      first_match = null;

      if (!searches.is_empty) {
        for (var i = 0; first_match == null; i++) {
          var child = flow.get_child_at_index (i);
          if (child == null)
            break;
          if (((LaunchpadTile) child).search_rank >= 0)
            first_match = (LaunchpadTile) child;
        }
        if (first_match != null)
          first_match.get_style_context ().add_class ("first-match");
      }

      update_view ();
    }

    // Adds what the same keys type in the other keyboard layouts, so a search
    // typed in the wrong one still finds the application
    void add_other_layouts (string text) {
      var keymap = Gdk.Keymap.get_for_display (get_display ());

      for (var group = 0; group < 4; group++) {
        var other = new GLib.StringBuilder ();
        unichar c;
        for (var i = 0; text.get_next_char (ref i, out c);) {
          Gdk.KeymapKey[] keys = {};
          unichar typed = 0;
          if (c != ' ' && keymap.get_entries_for_keyval (Gdk.unicode_to_keyval (c), out keys) && keys.length > 0)
            typed = typed_in_layout (keymap, keys[0], group);
          other.append_unichar (typed != 0 ? typed : c);
        }

        var search = other.str.down ().strip ();
        if (search != "" && !(search in searches))
          searches.add (search);
      }
    }

    // What a key types in another layout with the same modifiers, or 0 without
    // that layout. Not lookup_key (), which doesn't check that the key has the
    // layout, and returns what the keys after it type
    static unichar typed_in_layout (Gdk.Keymap keymap, Gdk.KeymapKey key, int group) {
      Gdk.KeymapKey[] entries;
      uint[] keyvals;
      if (!keymap.get_entries_for_keycode (key.keycode, out entries, out keyvals))
        return 0;

      // Both are as long, but the binding only sets the length of the last
      for (var i = 0; i < keyvals.length; i++)
        if (entries[i].group == group && entries[i].level == key.level)
          return (unichar) Gdk.keyval_to_unicode (keyvals[i]);

      return 0;
    }

    // Blurs what the monitor shows now. Window managers without a blur of
    // their own get one too, and a still picture costs nothing once made
    void take_background (Gdk.Rectangle geometry) {
      blurred = null;
      background = null;

      var width = int.max (1, geometry.width / BLUR_SHRINK), height = int.max (1, geometry.height / BLUR_SHRINK);

      // Made smaller by the X server, which then sends a 64th of the
      // monitor's pixels rather than all of them. The fast scaling is enough
      // for a picture that is blurred next
      var root = get_screen ().get_root_window ();
      var shrunk = root.create_similar_surface (Cairo.Content.COLOR, width, height);
      var shrunk_cr = new Cairo.Context (shrunk);
      shrunk_cr.scale ((double) width / geometry.width, (double) height / geometry.height);
      Gdk.cairo_set_source_window (shrunk_cr, root, -geometry.x, -geometry.y);
      shrunk_cr.get_source ().set_filter (Cairo.Filter.BILINEAR);
      shrunk_cr.paint ();

      var small = new Surface (width + 2 * BLUR_MARGIN, height + 2 * BLUR_MARGIN);
      unowned Cairo.Context small_cr = small.Context;
      small_cr.set_source_surface (shrunk, BLUR_MARGIN, BLUR_MARGIN);
      small_cr.get_source ().set_extend (Cairo.Extend.PAD);
      small_cr.paint ();
      small.gaussian_blur (BLUR_RADIUS);

      blurred = small;
      blurred_scale_x = (double) geometry.width / width;
      blurred_scale_y = (double) geometry.height / height;
      background = root.create_similar_surface (Cairo.Content.COLOR, geometry.width, geometry.height);
      paint_background ();
    }

    // The blurred desktop at full size, with the dark layer over it at the
    // transparency shown
    void paint_background () {
      if (blurred == null || background == null)
        return;

      var cr = new Cairo.Context (background);
      cr.set_operator (Cairo.Operator.SOURCE);
      cr.save ();
      cr.scale (blurred_scale_x, blurred_scale_y);
      cr.set_source_surface (blurred.Internal, -BLUR_MARGIN, -BLUR_MARGIN);
      cr.get_source ().set_filter (Cairo.Filter.BILINEAR);
      cr.paint ();
      cr.restore ();

      cr.set_operator (Cairo.Operator.OVER);
      set_shade (cr, 1.0 - shown_transparency / 100.0);
      cr.paint ();
    }

    // The dark layer the launchpad's contents are on
    static void set_shade (Cairo.Context cr, double alpha) {
      cr.set_source_rgba (0.07, 0.07, 0.10, alpha);
    }

    // The focus also goes for a moment while something grabs the keyboard, as
    // switching its layout does, so only another active window closes this one
    bool check_focus () {
      focus_timer_id = 0U;

      var window = (get_window () as Gdk.X11.Window);
      unowned Wnck.Window? active = Plank.get_wnck_screen ().get_active_window ();
      if (visible && window != null && active != null && active.get_xid () != window.get_xid ())
        hide ();

      return GLib.Source.REMOVE;
    }

    void launch (GLib.DesktopAppInfo info) {
      hide ();
      System.get_default ().launch (GLib.File.new_for_path (info.get_filename ()));
    }

    /**
     * Shows the launchpad on the monitor the pointer is on, or hides it if
     * it is showing.
     *
     * @param event_time the time of the event that asked for it, or 0
     */
    public void toggle (uint32 event_time) {
      if (visible) {
        hide ();
        return;
      }

      // A check left from the last time could close it as it opens
      cancel_focus_check ();
      reload ();
      update_recents ();

      // Back to the start. The tiles are filtered and sorted again only when
      // that changes them, as clearing the search does by itself
      var in_group = (open_group >= 0);
      open_group = -1;
      if (entry.text != "") {
        entry.text = "";
      } else if (in_group) {
        flow.invalidate_filter ();
        flow.invalidate_sort ();
      }
      scrolled.vadjustment.value = 0;

      unowned Gdk.Display display = get_display ();
      int x, y;
      display.get_default_seat ().get_pointer ().get_position (null, out x, out y);
      var monitor = display.get_monitor_at_point (x, y);
      var geometry = monitor.get_geometry ();

      take_background (geometry);

      // Placed on that monitor before it maps, and made full-screen there
      unfullscreen ();
      // Not set_default_size (), which only counts the first time it shows
      resize (geometry.width, geometry.height);
      move (geometry.x, geometry.y);
      // Its contents were shown as they were made
      show ();
      update_view ();
      // Named, as the window manager may otherwise pick the monitor it
      // was on last
      for (int i = 0; i < display.get_n_monitors (); i++) {
        if (display.get_monitor (i) == monitor) {
          fullscreen_on_monitor (get_screen (), i);
          break;
        }
      }

      // A shortcut brings no event time, and without one the window manager
      // may keep the keyboard with the window used last
      var window = (get_window () as Gdk.X11.Window);
      if (event_time == 0 && window != null)
        event_time = Gdk.X11.get_server_time (window);
      present_with_time (event_time);
      entry.grab_focus ();
    }

    // From a search to what showed before it, from a group to all of them,
    // and from there out of the launchpad, for Escape and the mouse alike
    void go_back () {
      close_popover ();
      if (entry.text != "")
        entry.text = "";
      else if (open_group >= 0)
        show_group (-1);
      else
        hide ();
    }

    public override bool key_press_event (Gdk.EventKey event) {
      // The slider takes its keys itself, and closes first
      if (popover.visible) {
        if (event.keyval != Gdk.Key.Escape)
          return base.key_press_event (event);
        close_popover ();
        return true;
      }

      // An input method's own Escape and BackSpace, for the text it composes
      if (composing)
        return base.key_press_event (event);

      if (event.keyval == Gdk.Key.Escape) {
        go_back ();
        return true;
      }

      if (event.keyval == Gdk.Key.BackSpace && entry.text == "" && open_group >= 0) {
        go_back ();
        return true;
      }

      if (base.key_press_event (event))
        return true;

      // Typing with a tile focused goes on with the search
      if (!entry.has_focus && entry.handle_event (event)) {
        entry.grab_focus_without_selecting ();
        entry.set_position (-1);
        return true;
      }

      return false;
    }

    public override bool button_press_event (Gdk.EventButton event) {
      // A double or triple click also sends an event of its own after its
      // presses, which would go back once more
      if (event.type != Gdk.EventType.BUTTON_PRESS)
        return Gdk.EVENT_PROPAGATE;

      // A press outside the slider only closes it
      if (close_popover ())
        return true;

      // The back button of a mouse
      if (event.button == 8) {
        go_back ();
        return true;
      }

      // the flow box and the entry don't consume presses, so check what was hit
      int ox, oy;
      get_window ().get_origin (out ox, out oy);
      var x = (int) event.x_root - ox;
      var y = (int) event.y_root - oy;

      // Only where the list shows: above and below it, the list's own
      // coordinates reach tiles scrolled out of view
      int fx = 0, fy = 0;
      unowned Gtk.FlowBox shown = (Gtk.FlowBox) stack.visible_child;
      unowned Gtk.FlowBoxChild? child = null;
      if (is_on (scrolled, x, y) && translate_coordinates (shown, x, y, out fx, out fy))
        child = shown.get_child_at_pos (fx, fy);
      if (child is LaunchpadTile && event.button == Gdk.BUTTON_SECONDARY) {
        show_app_menu (((LaunchpadTile) child).info, event);
        return true;
      }
      // Only a click goes back below, not a right click that missed
      if (child != null || event.button != Gdk.BUTTON_PRIMARY)
        return false;
      if (is_on (entry, x, y))
        return false;

      // a press that missed every tile goes back, or closes the launchpad
      go_back ();
      return true;
    }

    // Whether a point in the window is on a widget, which a translation of
    // its coordinates alone doesn't tell
    bool is_on (Gtk.Widget widget, int x, int y) {
      int wx, wy;
      return translate_coordinates (widget, x, y, out wx, out wy)
        && wx >= 0 && wy >= 0 && wx < widget.get_allocated_width () && wy < widget.get_allocated_height ();
    }

    public override bool draw (Cairo.Context cr) {
      // One paint: the background has the dark layer in it already
      cr.save ();
      cr.set_operator (Cairo.Operator.SOURCE);
      if (background != null)
        cr.set_source_surface (background, 0, 0);
      else
        set_shade (cr, get_screen ().is_composited () ? 1.0 - shown_transparency / 100.0 : 1.0);
      cr.paint ();
      cr.restore ();
      return base.draw (cr);
    }
  }
}
