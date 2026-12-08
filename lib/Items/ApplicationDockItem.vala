//
// Copyright (C) 2011-2012 Robert Dyer, Rico Tzschichholz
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
   * A dock item for applications (with .desktop launchers).
   */
  public class ApplicationDockItem : DockItem {
    // for FDO Desktop Actions
    // see http://standards.freedesktop.org/desktop-entry-spec/desktop-entry-spec-latest.html#extra-actions
    private const string DESKTOP_ACTION_KEY = "Actions";
    private const string DESKTOP_ACTION_GROUP_NAME = "Desktop Action %s";

    // for the Unity static quicklists
    // see https://wiki.edubuntu.org/Unity/LauncherAPI#Static_Quicklist_entries
    private const string UNITY_QUICKLISTS_KEY = "X-Ayatana-Desktop-Shortcuts";
    private const string UNITY_QUICKLISTS_SHORTCUT_GROUP_NAME = "%s Shortcut Group";
    private const string UNITY_QUICKLISTS_TARGET_KEY = "TargetEnvironment";
    private const string UNITY_QUICKLISTS_TARGET_VALUE = "Unity";

    private const int MAX_WINDOW_NAME_LENGTH = 80;

    private const string[] SUPPORTED_GETTEXT_DOMAINS_KEYS = { "X-Ubuntu-Gettext-Domain", "X-GNOME-Gettext-Domain" };

    /**
     * Signal fired when the item's 'keep in dock' menu item is pressed.
     */
    public signal void pin_launcher ();

    /**
     * Signal fired when the application associated with this item closes.
     */
    public signal void app_closed ();

    /**
     * Signal fired when the application associated with this item opened a new window.
     */
    public signal void app_window_added ();

    /**
     * Signal fired when the application associated with this item closed a window.
     */
    public signal void app_window_removed ();

#if HAVE_DBUSMENU
    /**
     * The dock item's quicklist-dbusmenu.
     */
    DbusmenuGtk.Client? Quicklist { get; set; default = null; }
#endif

    Bamf.Application ? app = null;
    /**
     * The BAMF application associated with this dock item.
     *
     * Note: Some applications may destroy their Bamf.Application object and
     * create a new one, leaving our reference pointing to an invalid object.
     * The getter defensively checks if the reference is still a valid
     * Bamf.Application instance before returning it.
     *
     * Originally discovered with LibreOffice:
     * See: [[https://bugs.launchpad.net/bamf/+bug/1026426]]
     * See: [[https://bugs.launchpad.net/plank/+bug/1029555]]
     */
    public Bamf.Application? App {
      internal get {
        // Defensive check: ensure our reference is still valid
        warn_if_fail (app == null || (app is Bamf.Application));
        if (app != null && !(app is Bamf.Application))
          app = null;

        return app;
      }
      internal construct set {
        if (app == value)
          return;

        if (app != null) {
          app_signals_disconnect (app);
          WindowControl.remove_merged_applications (app, merged_apps);
        }

        // A merged application that takes over is no longer merged, and an
        // item without an application keeps none
        if (value == null)
          clear_merged_applications ();
        else if (merged_apps.remove (value))
          merged_signals_disconnect (value);

        // An application replaced before it closes stays merged, as its
        // window may still arrive
        if (app != null && value != null && !app.is_closed ()) {
          merged_apps.add (app);
          merged_signals_connect (app);
        }

        app = value;

        if (app != null) {
          app_signals_connect (app);
          WindowControl.add_merged_applications (app, merged_apps);
          initialize_states ();
          if (app.is_running () && app.is_user_visible ())
            app_window_added ();
        } else {
          reset_application_status ();
        }
      }
    }

    // Other running applications for this launcher, when BAMF splits the
    // windows of one program across applications without a desktop file.
    // Created here, as App can be set before construct runs
    Gee.ArrayList<Bamf.Application> merged_apps = new Gee.ArrayList<Bamf.Application> ();

    // Focus moving between merged applications reports one inactive just
    // before the other active, so the item waits this long (ms) to go inactive
    const uint MERGED_INACTIVE_DELAY = 100U;

    uint merged_inactive_timer_id = 0U;

    // Whether the application asked for attention through the Unity
    // launcher API, which a dock restricted to some windows shows only
    // while the item has windows there
    bool unity_urgent = false;

    // The region last given to the windows of this item's applications, or
    // to those on the dock's monitor alone, and whether every one of them
    // got it
    Gdk.Rectangle icon_region;
    bool icon_region_set = false;

    // The side of the box last used as the minimize target while the dock
    // shows, in logical pixels
    int icon_box_side = 0;

    Gee.ArrayList<string> supported_mime_types;
    Gee.ArrayList<string> actions;
    Gee.HashMap<string, string> actions_map;
    bool accepts_files;

    string? unity_application_uri = null;
    string? unity_dbusname = null;

    /**
     * {@inheritDoc}
     */
    public ApplicationDockItem.with_dockitem_file (GLib.File file)
    {
      GLib.Object (Prefs : new DockItemPreferences.with_file (file));
    }

    /**
     * {@inheritDoc}
     */
    public ApplicationDockItem.with_dockitem_filename (string filename)
    {
      GLib.Object (Prefs : new DockItemPreferences.with_filename (filename));
    }

    construct
    {
      supported_mime_types = new Gee.ArrayList<string> ();
      actions = new Gee.ArrayList<string> ();
      actions_map = new Gee.HashMap<string, string> ();

      load_from_launcher ();
    }

    ~ApplicationDockItem () {
      supported_mime_types = null;
      actions = null;
      actions_map = null;

      if (merged_inactive_timer_id > 0U) {
        Source.remove (merged_inactive_timer_id);
        merged_inactive_timer_id = 0U;
      }

      App = null;
#if HAVE_DBUSMENU
      Quicklist = null;
#endif
    }

    void app_signals_connect (Bamf.Application app) {
      app.active_changed.connect_after (handle_active_changed);
      app.name_changed.connect_after (handle_name_changed);
      app.running_changed.connect_after (handle_running_changed);
      app.urgent_changed.connect_after (handle_urgent_changed);
      app.user_visible_changed.connect_after (handle_user_visible_changed);
      app.child_added.connect_after (handle_window_added);
      app.child_removed.connect_after (handle_window_removed);
      app.closed.connect_after (handle_closed);
    }

    void app_signals_disconnect (Bamf.Application app) {
      app.active_changed.disconnect (handle_active_changed);
      app.name_changed.disconnect (handle_name_changed);
      app.running_changed.disconnect (handle_running_changed);
      app.urgent_changed.disconnect (handle_urgent_changed);
      app.user_visible_changed.disconnect (handle_user_visible_changed);
      app.child_added.disconnect (handle_window_added);
      app.child_removed.disconnect (handle_window_removed);
      app.closed.disconnect (handle_closed);
    }

    void merged_signals_connect (Bamf.Application app) {
      app.active_changed.connect_after (handle_active_changed);
      app.urgent_changed.connect_after (handle_urgent_changed);
      app.child_added.connect_after (handle_window_added);
      app.child_removed.connect_after (handle_window_removed);
      app.closed.connect_after (handle_merged_closed);
    }

    void merged_signals_disconnect (Bamf.Application app) {
      app.active_changed.disconnect (handle_active_changed);
      app.urgent_changed.disconnect (handle_urgent_changed);
      app.child_added.disconnect (handle_window_added);
      app.child_removed.disconnect (handle_window_removed);
      app.closed.disconnect (handle_merged_closed);
    }

    void clear_merged_applications () {
      foreach (var merged in merged_apps)
        merged_signals_disconnect (merged);

      merged_apps.clear ();
    }

    void initialize_states ()
    requires (App != null)
    {
      handle_active_changed (App.is_active ());
      handle_urgent_changed (App.is_urgent ());

      update_indicator (UpdateIndicatorEvent.INITIALIZE);
    }

    /**
     * Merges another running application for this item's launcher, so that
     * its windows count as the item's.
     *
     * @param app the application to merge
     */
    internal void merge_application (Bamf.Application app) {
      if (app == App || merged_apps.contains (app))
        return;

      merged_apps.add (app);
      merged_signals_connect (app);

      handle_active_changed (app.is_active ());
      handle_urgent_changed (app.is_urgent ());
      update_indicator (UpdateIndicatorEvent.WINDOW_ADDED);

      app_window_added ();
    }

    /**
     * Moves the merged applications to an item that replaces this one.
     *
     * @param target the item replacing this one
     */
    internal void move_merged_applications_to (ApplicationDockItem target) {
      foreach (var merged in merged_apps)
        target.merge_application (merged);

      clear_merged_applications ();
    }

    /**
     * The side of the box to use as this item's minimize target while the
     * dock shows, following the zoom in steps from the box last used, as
     * next_icon_box_side () describes.
     *
     * @param normal_side the box side for the icon at its normal size
     * @param max_side the box side for the icon at its full zoom
     * @param zoomed_side the box side for the icon as zoomed now
     * @return the box side to use, in logical pixels
     */
    internal int follow_icon_box_side (int normal_side, int max_side, int zoomed_side) {
      icon_box_side = next_icon_box_side (normal_side, max_side, zoomed_side, icon_box_side);

      return icon_box_side;
    }

    /**
     * Gives the windows of this item's applications a region to minimize
     * to, unless every one of them already has it. A window that missed it,
     * as one Wnck doesn't know yet, gets it on the next call. A dock
     * restricted to its monitor that doesn't follow the active display
     * gives it only to the windows there, so whatever changes which windows
     * those are has to force it.
     *
     * @param region the region, in root window coordinates
     * @param force whether to give it anyway, as to a window just added
     */
    internal void set_icon_region (Gdk.Rectangle region, bool force) {
      if (!force && icon_region_set && icon_region == region)
        return;

      unowned DefaultApplicationDockItemProvider? default_provider = (Container as DefaultApplicationDockItemProvider);
      Gdk.Rectangle? monitor = (default_provider != null ? default_provider.get_icon_region_monitor () : null);

      icon_region = region;
      icon_region_set = WindowControl.update_icon_regions (App, region, monitor);
    }

    public bool is_running () {
      return (App != null && App.is_running ());
    }

    public bool is_window () {
      // Without a launcher the item only stands for the running windows
      return (Prefs.Launcher == "");
    }

    void handle_user_visible_changed (bool user_visible) {
      if (user_visible)
        app_window_added ();
      else
        app_window_removed ();
    }

    void handle_closed () {
      // A merged application takes over, preferring a running one to one
      // that is still starting, whose window may yet arrive
      Bamf.Application? next = null;
      foreach (var merged in merged_apps) {
        if (merged.is_closed ())
          continue;

        if (merged.is_running ()) {
          next = merged;
          break;
        }

        if (next == null)
          next = merged;
      }

      if (next != null) {
        App = next;
        return;
      }

      App = null;

      app_closed ();
    }

    void handle_merged_closed (Bamf.View view) {
      unowned Bamf.Application merged = (Bamf.Application) view;

      merged_signals_disconnect (merged);
      merged_apps.remove (merged);

      // Recompute from the applications left. The window count too, as libbamf
      // closes views without removing their windows when the daemon goes away
      handle_active_changed (false);
      handle_urgent_changed (false);
      update_indicator (UpdateIndicatorEvent.WINDOW_REMOVED);
    }

    // The item's state from its windows in the dock's scope, when the dock
    // is restricted to some windows: active while the active window is one
    // of them, urgent while one of them needs attention
    void get_scoped_state (DefaultApplicationDockItemProvider? provider,
                           out bool is_active, out bool is_urgent, out bool has_windows) {
      is_active = false;
      is_urgent = false;
      has_windows = false;

      if (App == null)
        return;

      unowned Wnck.Screen screen = WindowControl.get_wnck_screen ();
      var monitor = Helpers.restricted_monitor (provider);
      unowned Wnck.Workspace? workspace = null;
      if (Helpers.current_workspace_only (provider)) {
        // Like the window count, which counts nothing without an active workspace
        workspace = screen.get_active_workspace ();
        if (workspace == null)
          return;
      }

      unowned Wnck.Window? active_window = screen.get_active_window ();
      var apps = new Gee.ArrayList<Bamf.Application> ();
      apps.add (App);
      apps.add_all (merged_apps);

      foreach (var app in apps) {
        foreach (unowned Wnck.Window window in WindowControl.get_ordered_window_stack (app, monitor, workspace)) {
          if (window == active_window)
            is_active = true;
          if (window.needs_attention ())
            is_urgent = true;
          if (!window.is_skip_tasklist ())
            has_windows = true;
        }
      }
    }

    /**
     * Checks again whether the item is active and urgent, as the windows a
     * dock restricted to some of them shows, or their states, changed.
     */
    internal void update_scoped_state () {
      handle_active_changed (false);
      handle_urgent_changed (unity_urgent);
    }

    void handle_active_changed (bool is_active) {
      unowned DefaultApplicationDockItemProvider? default_provider = (Container as DefaultApplicationDockItemProvider);

      if (Helpers.is_scoped (default_provider)) {
        // Only the windows the dock shows count
        bool is_urgent, has_windows;
        get_scoped_state (default_provider, out is_active, out is_urgent, out has_windows);
      } else {
        // The item is active while any of its applications is
        is_active = is_active || (App != null && App.is_active ());
        foreach (var merged in merged_apps)
          is_active = is_active || merged.is_active ();
      }

      var was_active = (State & ItemState.ACTIVE) == ItemState.ACTIVE;

      // Recheck shortly before going inactive while applications are merged;
      // the recheck runs with the timer still set, so it applies the result
      if (!is_active && was_active && !merged_apps.is_empty && merged_inactive_timer_id == 0U) {
        merged_inactive_timer_id = Gdk.threads_add_timeout (MERGED_INACTIVE_DELAY, () => {
          handle_active_changed (false);
          merged_inactive_timer_id = 0U;
          return false;
        });
        return;
      }

      if (is_active && !was_active) {
        LastActive = GLib.get_monotonic_time ();
        State |= ItemState.ACTIVE;
      } else if (!is_active && was_active) {
        LastActive = GLib.get_monotonic_time ();
        State &= ~ItemState.ACTIVE;
      }
    }

    void handle_name_changed (string old_name, string new_name) {
      // do nothing if name and icon are coming from the desktop-file
      if (Prefs.Launcher == "")
        Text = new_name;
    }

    void handle_running_changed (bool is_running) {
      if (!is_running) {
        reset_application_status ();
        return;
      }

      update_indicator (UpdateIndicatorEvent.RUNNING_CHANGED);

      app_window_added ();
    }

    public void set_urgent (bool is_urgent) {
      unity_urgent = is_urgent;
      handle_urgent_changed (is_urgent);
    }

    void handle_urgent_changed (bool is_urgent) {
      unowned DefaultApplicationDockItemProvider? default_provider = (Container as DefaultApplicationDockItemProvider);

      if (Helpers.is_scoped (default_provider)) {
        // Only the windows the dock shows count, and a request through the
        // Unity launcher API, which names no window, while it shows any
        bool is_active, has_windows;
        get_scoped_state (default_provider, out is_active, out is_urgent, out has_windows);
        is_urgent = is_urgent || (unity_urgent && has_windows);
      } else {
        // The item is urgent while any of its applications is
        is_urgent = is_urgent || (App != null && App.is_urgent ());
        foreach (var merged in merged_apps)
          is_urgent = is_urgent || merged.is_urgent ();
      }

      var was_urgent = (State & ItemState.URGENT) == ItemState.URGENT;

      if (is_urgent && !was_urgent) {
        LastUrgent = GLib.get_monotonic_time ();
        State |= ItemState.URGENT;
      } else if (!is_urgent && was_urgent) {
        State &= ~ItemState.URGENT;
      }
    }

    void handle_window_added (Bamf.View? child) {
      if (!(child is Bamf.Window))
        return;

      update_indicator (UpdateIndicatorEvent.WINDOW_ADDED);

      app_window_added ();
    }

    void handle_window_removed (Bamf.View? child) {
      if (!(child is Bamf.Window))
        return;

      update_indicator (UpdateIndicatorEvent.WINDOW_REMOVED);

      app_window_removed ();
    }

    public void external_update_indicator () {
      update_indicator (UpdateIndicatorEvent.EXTERNAL);
    }

    void update_indicator (UpdateIndicatorEvent event) {
      var is_running = is_running ();

      if (!is_running) {
        if (Indicator != IndicatorState.NONE)
          Indicator = IndicatorState.NONE;
        return;
      }

      unowned DefaultApplicationDockItemProvider? default_provider = (Container as DefaultApplicationDockItemProvider);
      int window_count = Helpers.window_count (App, default_provider);

      bool trigger_update = false;

      if (window_count == 0) {
        if (Indicator != IndicatorState.NONE) {
          Indicator = IndicatorState.NONE;
        }
        if (event == UpdateIndicatorEvent.WINDOW_REMOVED) {
          trigger_update = true;
        }
      } else if (window_count == 1) {
        if (Indicator != IndicatorState.SINGLE) {
          Indicator = IndicatorState.SINGLE;
        }
        if (event != UpdateIndicatorEvent.WINDOW_REMOVED) {
          trigger_update = true;
        }
      } else {
        if (Indicator != IndicatorState.SINGLE_PLUS) {
          Indicator = IndicatorState.SINGLE_PLUS;
        }
        if (event == UpdateIndicatorEvent.RUNNING_CHANGED) {
          trigger_update = true;
        }
      }

      if (event == UpdateIndicatorEvent.EXTERNAL) {
        return;
      }

      if (!trigger_update) {
        return;
      }

      // If the item isn't transient, then it will always be on the dock,
      // no need to update visible elements.
      unowned TransientDockItem? transient = (this as TransientDockItem);
      if (transient == null) {
        return;
      }

      default_provider?.trigger_update_visible_elements (false);
    }

    inline void reset_application_status () {
      handle_urgent_changed (false);
      handle_active_changed (false);

      if (Indicator != IndicatorState.NONE)
        Indicator = IndicatorState.NONE;
    }

    void launch () {
      System.get_default ().launch (File.new_for_uri (Prefs.Launcher));
    }

    void launch_action (string exec, string action_id) {
      unowned AppLaunchContext context = System.get_default ().context;

      // GLib activates D-Bus applications and honors Terminal and Path;
      // Unity shortcuts and launchers it can't load fall back to the command line
      if (action_id != "") {
        try {
          var info = new DesktopAppInfo.from_filename (Filename.from_uri (Prefs.Launcher));
          if (info != null) {
            info.launch_action (action_id, context);
            return;
          }
        } catch (ConvertError e) {
          warning (e.message);
        }
      }

      try {
        AppInfo.create_from_commandline (exec, null, AppInfoCreateFlags.NONE).launch (null, context);
      } catch (Error e) {
        warning (e.message);
      }
    }

    /**
     * {@inheritDoc}
     */
    protected override AnimationType on_clicked (PopupButton button, Gdk.ModifierType mod, uint32 event_time) {
      unowned DefaultApplicationDockItemProvider? default_provider = (Container as DefaultApplicationDockItemProvider);

      if (!is_window ()) {
        if (button == PopupButton.MIDDLE
            || (button == PopupButton.LEFT && (App == null || Helpers.window_count (App, default_provider) == 0
                                               || (mod & Gdk.ModifierType.CONTROL_MASK) == Gdk.ModifierType.CONTROL_MASK))) {
          launch ();
          return AnimationType.BOUNCE;
        }
      }

      if (button == PopupButton.LEFT && App != null && Helpers.window_count (App, default_provider) > 0) {
        unowned Wnck.Workspace? workspace = null;
        if (Helpers.current_workspace_only (default_provider))
          workspace = WindowControl.get_wnck_screen ().get_active_workspace ();

        WindowControl.smart_focus (App, event_time, Helpers.bring_to_current_workspace (default_provider),
                                   Helpers.restricted_monitor (default_provider), workspace);
        return AnimationType.DARKEN;
      }

      return AnimationType.NONE;
    }

    /**
     * {@inheritDoc}
     */
    protected override AnimationType on_scrolled (Gdk.ScrollDirection direction, Gdk.ModifierType mod, uint32 event_time) {
      // The windows the menu and the previews list, in their order
      var windows = get_window_list ();
      if (windows.is_empty)
        return AnimationType.NONE;

      if (GLib.get_monotonic_time () - LastScrolled < ITEM_SCROLL_DURATION * 1000)
        return AnimationType.DARKEN;

      LastScrolled = GLib.get_monotonic_time ();

      var xids = new Array<uint32> ();
      foreach (var window in windows) {
        // append_val takes the address of its argument
        uint32 xid = window.get_xid ();
        xids.append_val (xid);
      }

      if (direction == Gdk.ScrollDirection.UP || direction == Gdk.ScrollDirection.LEFT) {
        WindowControl.focus_previous (xids, event_time);
      } else {
        WindowControl.focus_next (xids, event_time);
      }

      return AnimationType.DARKEN;
    }

    /**
     * Shortens a window's name for display, dropping this item's
     * application name, or a run of its words, when the window's name
     * starts or ends with it.
     *
     * @param window_name the window's name
     * @return the shortened name
     */
    internal string shorten_window_name (string window_name) {
      const string[] WINDOW_NAME_PATTERN = { "%s - (.+)", "(.+) - %s", "%s – (.+)", "(.+) – %s", "%s: (.+)" };
      const string[] APP_NAME_DELIMITER = { " ", "-", "–" };

      string[] app_strings = null;
      foreach (unowned string d in APP_NAME_DELIMITER) {
        app_strings = string_split_combine (Text, d);
        if (app_strings.length > 1)
          break;
      }

      MatchInfo? m;
      foreach (unowned string p in WINDOW_NAME_PATTERN) {
        foreach (unowned string s in app_strings) {
          if (s.char_count () < 3)
            continue;

          try {
            var escaped_s = Regex.escape_string (s);
            var r = new Regex ("^%s$".printf (p.printf (escaped_s)),
                               RegexCompileFlags.CASELESS | RegexCompileFlags.ANCHORED | RegexCompileFlags.DOLLAR_ENDONLY,
                               RegexMatchFlags.ANCHORED | RegexMatchFlags.NOTEMPTY);
            r.match (window_name, RegexMatchFlags.ANCHORED | RegexMatchFlags.NOTEMPTY, out m);
            if (m.matches ())
              return m.fetch (1);
          } catch (RegexError e) {
            warning (e.message);
          }
        }
      }

      return window_name;
    }

    /**
     * The windows this item lists in its menu and window previews: those of
     * its applications that aren't transient, are user visible and that
     * Wnck knows, and only those on the current workspace or the dock's
     * monitor when the dock is restricted to them, by the same tests as the
     * window count. Scrolling on the item cycles through the same list.
     *
     * @return the windows, in the order they opened, oldest first
     */
    internal Gee.ArrayList<Bamf.Window> get_window_list () {
      var window_list = new Gee.ArrayList<Bamf.Window> ();

      if (App == null)
        return window_list;

      var windows = App.get_windows ();
      foreach (var merged in merged_apps)
        windows.concat (merged.get_windows ());

      unowned DefaultApplicationDockItemProvider? default_provider = (Container as DefaultApplicationDockItemProvider);
      bool cw_only = Helpers.current_workspace_only (default_provider);
      unowned Wnck.Workspace? active_workspace = WindowControl.get_wnck_screen ().get_active_workspace ();
      var monitor = Helpers.restricted_monitor (default_provider);

      foreach (var window in windows) {
        if (window == null || window.get_transient () != null || !window.is_user_visible ())
          continue;

        // Like the window count, which leaves out windows Wnck doesn't know
        // yet, as while it lags BAMF for a new window
        unowned Wnck.Window? wnck_window = WindowControl.get_wnck_window (window.get_xid ());
        if (wnck_window == null)
          continue;

        // Like the window count, which counts nothing without an active workspace
        if (cw_only && (active_workspace == null || !WindowControl.window_is_on_workspace (wnck_window, active_workspace)))
          continue;

        // Like the window count, when restricted to the dock's monitor
        if (monitor != null && !WindowControl.window_is_on_monitor (wnck_window, monitor))
          continue;

        window_list.add (window);
      }

      if (window_list.size < 2)
        return window_list;

      // BAMF lists the newest first, and the item's own application before
      // the merged ones; Wnck keeps the window manager's mapping order,
      // oldest first, which every window here is in, as Wnck knows them all
      var by_xid = new Gee.HashMap<ulong, Bamf.Window> ();
      foreach (var window in window_list)
        by_xid[window.get_xid ()] = window;

      var ordered = new Gee.ArrayList<Bamf.Window> ();
      foreach (unowned Wnck.Window wnck_window in WindowControl.get_wnck_screen ().get_windows ()) {
        var window = by_xid[wnck_window.get_xid ()];
        if (window != null)
          ordered.add (window);
      }

      return ordered;
    }

    /**
     * {@inheritDoc}
     */
    public override Gee.ArrayList<Gtk.MenuItem> get_menu_items () {
      var items = new Gee.ArrayList<Gtk.MenuItem> ();

      unowned DefaultApplicationDockItemProvider? default_provider = (Container as DefaultApplicationDockItemProvider);
      var window_count = Helpers.window_count (App, default_provider);

      if (default_provider != null
          && !default_provider.Prefs.LockItems
          && !is_window ()) {
        var item = new Gtk.CheckMenuItem.with_mnemonic (_("_Keep in Dock"));
        item.active = !(this is TransientDockItem);
        item.activate.connect (() => pin_launcher ());
        items.add (item);
      }

      var event_time = Gtk.get_current_event_time ();
      if (is_running () && window_count > 0) {
        var item = create_menu_item ((window_count > 1 ? _("_Close All") : _("_Close")), "window-close-symbolic;;window-close");
        // Restricted to a monitor, the windows elsewhere stay open, matching
        // the count the label is chosen by
        var monitor = Helpers.restricted_monitor (default_provider);
        if (Helpers.current_workspace_only (default_provider)) {
          item.activate.connect (() => WindowControl.close_all_in_workspace (App, event_time, monitor));
        } else {
          item.activate.connect (() => WindowControl.close_all (App, event_time, monitor));
        }
        items.add (item);
      }

#if HAVE_DBUSMENU
      if (Quicklist != null) {
        if (items.size > 0)
          items.add (new Gtk.SeparatorMenuItem ());

        var dm_root = Quicklist.get_root ();
        if (dm_root != null) {
          Logger.verbose ("%i quicklist menuitems for %s", dm_root.get_children ().length (), Text);
          foreach (var menuitem in dm_root.get_children ())
            items.add (Quicklist.menuitem_get (menuitem));
        }
      }
#endif

      if (!is_window () && actions.size > 0) {
        if (items.size > 0)
          items.add (new Gtk.SeparatorMenuItem ());

        foreach (var s in actions) {
          var values = actions_map.get (s).split (";;");

          var item = create_menu_item (s, values[1], true);
          item.activate.connect (() => launch_action (values[0], values[2]));
          items.add (item);
        }
      }

      if (is_running () && window_count > 1) {
        var window_list = get_window_list ();

        // The count can include windows the list leaves out, so it may be empty
        if (items.size > 0 && window_list.size > 0)
          items.add (new Gtk.SeparatorMenuItem ());

        bool bring_to_current = Helpers.bring_to_current_workspace (default_provider);

        foreach (var window in window_list) {
          var window_name = window.get_name ();
          window_name = shorten_window_name (window_name);
          window_name = Helpers.truncate_middle (window_name, MAX_WINDOW_NAME_LENGTH);

          var window_item = new Gtk.MenuItem ();
          var box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
          box.margin_end = 5;

          int width = 48;
          int height = 1000000;

          Gtk.Image image;

          var pbuf = WindowControl.get_window_thumbnail (window);
          if (pbuf == null) {
            pbuf = WindowControl.get_window_icon (window);
          }

          if (pbuf != null) {
            if (width != pbuf.width) {
              pbuf = DrawingService.ar_scale (pbuf, width, height);
            }
            image = new Gtk.Image.from_pixbuf (pbuf);
          } else {
            image = new Gtk.Image.from_icon_name (Icon, Gtk.IconSize.MENU);
          }

          var label = new Gtk.Label (window_name);
          label.halign = Gtk.Align.START;
          label.valign = Gtk.Align.CENTER;
          label.hexpand = true;

          var close_icon = new Gtk.Image.from_icon_name ("window-close-symbolic", Gtk.IconSize.MENU);

          box.pack_start (image, false, false, 0);
          box.pack_start (label, true, true, 0);
          box.pack_end (close_icon, false, false, 0);

          window_item.add (box);
          window_item.show_all ();

          bool was_close_click = false;

          window_item.button_release_event.connect ((event) => {
            if (Helpers.is_point_on_widget (window_item, close_icon, event.x, event.y)) {
              was_close_click = true;
              WindowControl.close_window (window, event_time);
            }

            return false;
          });

          window_item.activate.connect (() => {
            if (was_close_click) {
              return;
            }

            // The active window too, which the window manager simply keeps
            // in front
            WindowControl.focus_window (window, event_time, bring_to_current);
          });

          // The active window's title is bold, as in the window previews
          if (window.is_active ()) {
            label.set_attributes (Helpers.bold_attributes ());
          }

          items.add (window_item);
        }
      }

      return items;
    }

    /**
     * {@inheritDoc}
     */
    public override string get_drop_text () {
      return _("Drop to open with %s").printf (Text);
    }

    /**
     * {@inheritDoc}
     */
    public override bool can_accept_drop (Gee.ArrayList<string> uris) {
      if (uris == null || is_window ())
        return false;

      // If no mime types specified but Exec accepts files, allow any file
      if (supported_mime_types.size == 0)
        return accepts_files;

      try {
        foreach (var uri in uris) {
          var info = File.new_for_uri (uri).query_info (FileAttribute.STANDARD_CONTENT_TYPE, FileQueryInfoFlags.NONE);
          unowned string uri_content_type = info.get_content_type ();
          foreach (var content_type in supported_mime_types)
            if (ContentType.is_a (uri_content_type, content_type) || ContentType.equals (uri_content_type, content_type))
              return true;
        }
      } catch {}

      return false;
    }

    /**
     * {@inheritDoc}
     */
    public override bool accept_drop (Gee.ArrayList<string> uris) {
      var files = new File[uris.size];
      for (int i = 0; i < uris.size; i++)
        files[i] = File.new_for_uri (uris[i]);

      System.get_default ().launch_with_files (File.new_for_uri (Prefs.Launcher), files);

      return true;
    }

    /**
     * {@inheritDoc}
     */
    protected override void load_from_launcher () {
      if (Prefs.Launcher == "")
        return;

      unity_update_application_uri ();

      string icon, text;
      parse_launcher (Prefs.Launcher, out icon, out text, actions, actions_map, supported_mime_types, out accepts_files);
      Icon = icon;
      ForcePixbuf = null;
      Text = text;
    }

    /**
     * Parses a launcher to get the text, icon and actions.
     *
     * @param launcher the launcher file (.desktop file) to parse
     * @param icon the icon key from the launcher
     * @param text the text key from the launcher
     * @param actions a list of all actions by name
     * @param actions_map a map of actions from name to exec;;icon;;id, where id is empty for Unity shortcuts
     * @param mimes a list of all supported mime types
     * @param accepts_files whether the Exec key contains file/URL arguments (%F, %f, %U, %u)
     */
    public static void parse_launcher (string launcher, out string icon, out string text, Gee.ArrayList<string>? actions = null, Gee.Map<string, string>? actions_map = null, Gee.ArrayList<string>? mimes = null, out bool accepts_files = null) {
      icon = "";
      text = "";
      accepts_files = false;

      if (launcher == null || launcher == "")
        return;

      KeyFile file;

      try {
        file = new KeyFile ();
        file.load_from_file (Filename.from_uri (launcher), 0);
      } catch (Error e) {
        critical ("%s: %s", launcher, e.message);
        return;
      }

      try {
        text = file.get_locale_string (KeyFileDesktop.GROUP, KeyFileDesktop.KEY_NAME);

        if (file.has_key (KeyFileDesktop.GROUP, KeyFileDesktop.KEY_ICON))
          icon = file.get_locale_string (KeyFileDesktop.GROUP, KeyFileDesktop.KEY_ICON);

        var type = file.get_string (KeyFileDesktop.GROUP, KeyFileDesktop.KEY_TYPE);
        switch (type) {
        default :
        case KeyFileDesktop.TYPE_APPLICATION :
          // Check if Exec key contains file/URL arguments
          if (file.has_key (KeyFileDesktop.GROUP, KeyFileDesktop.KEY_EXEC)) {
            var exec = file.get_string (KeyFileDesktop.GROUP, KeyFileDesktop.KEY_EXEC).down ();
            accepts_files = (exec.contains ("%f") || exec.contains ("%u"));
          }
          break;
        case KeyFileDesktop.TYPE_DIRECTORY :
          if (icon == "")
            icon = "inode-directory";
          return;
        case KeyFileDesktop.TYPE_LINK :
          if (icon == "")
            icon = "document";
          return;
        }
      } catch (KeyFileError e) {
        critical ("%s: %s", launcher, e.message);
        return;
      }

      try {
        if (mimes != null && file.has_key (KeyFileDesktop.GROUP, KeyFileDesktop.KEY_MIME_TYPE)) {
          var mimestrings = file.get_string_list (KeyFileDesktop.GROUP, KeyFileDesktop.KEY_MIME_TYPE);
          foreach (unowned string mime in mimestrings)
            mimes.add (ContentType.from_mime_type (mime));
        }

        string? textdomain = null;
        foreach (unowned string domain_key in SUPPORTED_GETTEXT_DOMAINS_KEYS)
          if (file.has_key (KeyFileDesktop.GROUP, domain_key)) {
            textdomain = file.get_string (KeyFileDesktop.GROUP, domain_key);
            break;
          }

        // get FDO Desktop Actions
        // see http://standards.freedesktop.org/desktop-entry-spec/desktop-entry-spec-latest.html#extra-actions
        // get the Unity static quicklists
        // see https://wiki.edubuntu.org/Unity/LauncherAPI#Static Quicklist entries
        if (actions != null && actions_map != null) {
          actions.clear ();
          actions_map.clear ();

          string[] keys = { DESKTOP_ACTION_KEY, UNITY_QUICKLISTS_KEY };

          foreach (unowned string key in keys) {
            if (!file.has_key (KeyFileDesktop.GROUP, key))
              continue;

            foreach (unowned string action in file.get_string_list (KeyFileDesktop.GROUP, key)) {
              // Only actions listed in Actions= with a Desktop Action group can
              // be launched by id, Unity shortcuts only have a command line
              var action_id = (key == DESKTOP_ACTION_KEY ? action : "");
              var group = DESKTOP_ACTION_GROUP_NAME.printf (action);
              if (!file.has_group (group)) {
                action_id = "";
                group = UNITY_QUICKLISTS_SHORTCUT_GROUP_NAME.printf (action);
                if (!file.has_group (group))
                  continue;
              }

              // check for TargetEnvironment
              if (file.has_key (group, UNITY_QUICKLISTS_TARGET_KEY)) {
                var target = file.get_string (group, UNITY_QUICKLISTS_TARGET_KEY);
                if (target != UNITY_QUICKLISTS_TARGET_VALUE && target != "Plank")
                  continue;
              }

              // check for NotShowIn
              if (file.has_key (group, KeyFileDesktop.KEY_NOT_SHOW_IN)) {
                var found = false;

                foreach (unowned string s in file.get_string_list (group, KeyFileDesktop.KEY_NOT_SHOW_IN))
                  if (s == "Plank") {
                    found = true;
                    break;
                  }

                if (found)
                  continue;
              }

              // check for OnlyShowIn
              if (file.has_key (group, KeyFileDesktop.KEY_ONLY_SHOW_IN)) {
                var found = false;

                foreach (unowned string s in file.get_string_list (group, KeyFileDesktop.KEY_ONLY_SHOW_IN))
                  if (s == UNITY_QUICKLISTS_TARGET_VALUE || s == "Plank") {
                    found = true;
                    break;
                  }

                if (!found)
                  continue;
              }

              var action_name = file.get_locale_string (group, KeyFileDesktop.KEY_NAME);

              var action_icon = "";
              if (file.has_key (group, KeyFileDesktop.KEY_ICON))
                action_icon = file.get_locale_string (group, KeyFileDesktop.KEY_ICON);

              var action_exec = "";
              if (file.has_key (group, KeyFileDesktop.KEY_EXEC))
                action_exec = file.get_string (group, KeyFileDesktop.KEY_EXEC);

              // apply given gettext-domain if available
              if (textdomain != null)
                action_name = GLib.dgettext (textdomain, action_name).dup ();

              actions.add (action_name);
              actions_map.set (action_name, "%s;;%s;;%s".printf (action_exec, action_icon, action_id));
            }
          }
        }
      } catch (KeyFileError e) {
        critical ("%s: %s", launcher, e.message);
        return;
      }
    }

    void unity_update_application_uri () {
      unity_application_uri = null;

      // The launcher is the item's .desktop file, even when BAMF has none, and
      // badge updates name it by its plain (unescaped) filename
      unowned string launcher = Launcher;
      if (launcher == "")
        return;

      var basename = File.new_for_uri (launcher).get_basename ();
      if (basename == null || basename == "")
        return;

      unity_application_uri = "application://%s".printf (basename);
    }

    /**
     * Get libunity application URI
     *
     * @return the libunity application uri of this item, or NULL
     */
    public unowned string ? get_unity_application_uri () {
      return unity_application_uri;
    }

    /**
     * Get current libunity dbusname
     *
     * @return the dbusname which provides the LauncherEntry interface, or NULL
     */
    public unowned string ? get_unity_dbusname () {
      return unity_dbusname;
    }

    /**
     * Whether this item provides information worth showing
     */
    public bool has_unity_info () {
      return (ProgressVisible || CountVisible);
    }

    /**
     * Update this item's remote libunity value based on the given data
     *
     * @param sender_name the corressponding dbusname
     * @param prop_iter the data in a standardize format from libunity
     */
    public void unity_update (string sender_name, VariantIter prop_iter) {
      unity_dbusname = sender_name;

      string prop_key;
      Variant prop_value;

      while (prop_iter.next ("{sv}", out prop_key, out prop_value)) {
        if (prop_key == "count") {
          var val = prop_value.get_int64 ();
          if (Count != val)
            Count = val;
        } else if (prop_key == "count-visible") {
          var val = prop_value.get_boolean ();
          if (CountVisible != val)
            CountVisible = val;
        } else if (prop_key == "progress") {
          var val = nround (prop_value.get_double (), 3U);
          if (Progress != val)
            Progress = val;
        } else if (prop_key == "progress-visible") {
          var val = prop_value.get_boolean ();
          if (ProgressVisible != val)
            ProgressVisible = val;
        } else if (prop_key == "urgent") {
          set_urgent (prop_value.get_boolean ());
#if HAVE_DBUSMENU
        } else if (prop_key == "quicklist") {
          /* The value is the object path of the dbusmenu */
          unowned string dbus_path = prop_value.get_string ();
          // Make sure we don't update our Quicklist instance if isn't necessary
          if (Quicklist == null || Quicklist.dbus_object != dbus_path)
            if (dbus_path != "") {
              Logger.verbose ("Loading dynamic quicklists for %s (%s)", Text, sender_name);
              Quicklist = new DbusmenuGtk.Client (sender_name, dbus_path);
            } else {
              Quicklist = null;
            }
#endif
        }
      }
    }

    /**
     * Reset this item's remote libunity values
     */
    public void unity_reset () {
      unity_dbusname = null;

      Count = 0;
      CountVisible = false;
      Progress = 0.0;
      ProgressVisible = false;
      set_urgent (false);
#if HAVE_DBUSMENU
      Quicklist = null;
#endif
    }
  }
}
