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
  public enum Struts {
    LEFT,
    RIGHT,
    TOP,
    BOTTOM,
    LEFT_START,
    LEFT_END,
    RIGHT_START,
    RIGHT_END,
    TOP_START,
    TOP_END,
    BOTTOM_START,
    BOTTOM_END,
    N_VALUES
  }

  public class WindowControl : GLib.Object {
    // when working on a group of windows, wait this amount (in ms) between each action
    public const uint WINDOW_GROUP_DELAY = 10U;
    // when changing a viewport, wait this time (for viewport change animations) before continuing
    public const uint VIEWPORT_CHANGE_DELAY = 200U;

    static uint delayed_focus_timer_id = 0U;
    static ulong delayed_focus_xid = 0UL;

    // Applications whose windows count as those of another application, one
    // list for each dock's item tracking it
    static Gee.HashMap<Bamf.Application, Gee.ArrayList<Gee.List<Bamf.Application>>>? merged_applications = null;

    // Action type for pending operations
    enum PendingActionType {
      MINIMIZE,
      UNMINIMIZE,
      CENTER_AND_FOCUS,
      SCHEDULE_DELAYED_FOCUS
    }

    // A single pending operation with its own XIDs and event time
    class PendingOperation {
      public PendingActionType action_type;
      public Gee.ArrayList<ulong> xids;
      public uint32 event_time;
      public int index;
      public uint window_count; // Used by SCHEDULE_DELAYED_FOCUS

      public PendingOperation (PendingActionType action_type, Gee.ArrayList<ulong> xids, uint32 event_time, uint window_count = 0) {
        this.action_type = action_type;
        this.xids = xids;
        this.event_time = event_time;
        this.index = 0;
        this.window_count = window_count;
      }
    }

    // Queue of pending operations
    static Gee.ArrayQueue<PendingOperation>? pending_queue = null;
    static uint pending_timer_id = 0U;

    /**
     * Process a list of windows with a delayed action between each.
     * Operations are queued and processed in order with 10ms delays.
     * Uses XIDs to avoid use-after-free in timeouts.
     *
     * @param windows the list of windows to process
     * @param action_type the type of action to perform
     * @param event_time the event time for window operations
     */
    static void process_windows (Gee.ArrayList<unowned Wnck.Window> windows, PendingActionType action_type, uint32 event_time) {
      if (windows.size == 0)
        return;

      // Convert to XIDs
      var xids = new Gee.ArrayList<ulong> ();
      foreach (unowned Wnck.Window window in windows) {
        if (window != null)
          xids.add (window.get_xid ());
      }

      if (xids.size == 0)
        return;

      queue_operation (new PendingOperation (action_type, xids, event_time));
    }

    static void queue_operation (PendingOperation op) {
      // Initialize queue if needed
      if (pending_queue == null)
        pending_queue = new Gee.ArrayQueue<PendingOperation> ();

      // Add operation to queue
      pending_queue.offer (op);

      // Start processing if not already running
      if (pending_timer_id == 0U)
        process_pending_operations ();
    }

    static void process_pending_operations () {
      while (true) {
        // Get current operation from front of queue
        // When empty, set pending_queue to null to free memory - a new queue
        // will be allocated on demand when the next operation is queued
        if (pending_queue == null || pending_queue.is_empty) {
          pending_queue = null;
          pending_timer_id = 0U;
          return;
        }

        PendingOperation? op = pending_queue.peek ();
        if (op == null) {
          pending_queue = null;
          pending_timer_id = 0U;
          return;
        }

        // Check if current operation is complete
        if (op.index >= op.xids.size) {
          // Remove completed operation and move to next
          pending_queue.poll ();
          continue;
        }

        // Handle SCHEDULE_DELAYED_FOCUS specially - single XID, calls schedule_delayed_focus
        // No delay after this operation to match original timing
        if (op.action_type == PendingActionType.SCHEDULE_DELAYED_FOCUS) {
          if (op.xids.size > 0) {
            unowned Wnck.Window? window = get_wnck_window (op.xids[0]);
            if (window != null) {
              schedule_delayed_focus (window, op.window_count, op.event_time);
            }
          }
          pending_queue.poll ();
          // Continue immediately without delay
          continue;
        }

        // Look up window by XID - returns null if window was closed
        unowned Wnck.Window? window = get_wnck_window (op.xids[op.index]);
        if (window != null) {
          switch (op.action_type) {
          case PendingActionType.MINIMIZE:
            window.minimize ();
            break;
          case PendingActionType.UNMINIMIZE:
            window.unminimize (op.event_time);
            break;
          case PendingActionType.CENTER_AND_FOCUS:
            center_and_focus_window (window, op.event_time);
            break;
          default:
            // SCHEDULE_DELAYED_FOCUS handled above
            break;
          }
        }

        op.index++;

        // Schedule next window with delay
        pending_timer_id = Gdk.threads_add_timeout (WINDOW_GROUP_DELAY, () => {
          pending_timer_id = 0U;
          process_pending_operations ();
          return false;
        });
        return;
      }
    }

    WindowControl () {
    }

#if HAVE_WNCK_HANDLE
    static Wnck.Handle? wnck_handle = null;

    static unowned Wnck.Handle get_handle () {
      if (wnck_handle == null)
        wnck_handle = new Wnck.Handle (Wnck.ClientType.PAGER);
      return wnck_handle;
    }
#endif

    // All wnck entry points funnel through these two accessors. Built
    // against libwnck >= 43 they use our own WnckHandle; older libwnck
    // (3.36/40) predates the public handle API, so they fall back to the
    // library-global entry points (only deprecated from 43 onward).
    public static unowned Wnck.Screen get_wnck_screen () {
#if HAVE_WNCK_HANDLE
      return get_handle ().get_default_screen ();
#else
      return Wnck.Screen.get_default ();
#endif
    }

    public static unowned Wnck.Window? get_wnck_window (ulong xid) {
#if HAVE_WNCK_HANDLE
      return get_handle ().get_window (xid);
#else
      return Wnck.Window.@get (xid);
#endif
    }

    // X error traps on the default display, replacing the deprecated
    // global Gdk.error_trap_push/pop
    static void error_trap_push () {
      unowned Gdk.X11.Display? display = Gdk.Display.get_default () as Gdk.X11.Display;
      if (display != null)
        display.error_trap_push ();
    }

    static int error_trap_pop () {
      unowned Gdk.X11.Display? display = Gdk.Display.get_default () as Gdk.X11.Display;
      if (display == null)
        return 0;
      return display.error_trap_pop ();
    }

    // For hot paths: skips the display roundtrip that error_trap_pop performs
    static void error_trap_pop_ignored () {
      unowned Gdk.X11.Display? display = Gdk.Display.get_default () as Gdk.X11.Display;
      if (display != null)
        display.error_trap_pop_ignored ();
    }

    public static void initialize () {
#if !HAVE_WNCK_HANDLE
      // Pre-43 libwnck: the client type applies to the library-global
      // default handle and must be set before its first use
      Wnck.set_client_type (Wnck.ClientType.PAGER);
#endif

      unowned Wnck.Screen screen = get_wnck_screen ();

      // Make sure internal window-list of Wnck is most up to date
      error_trap_push ();

      screen.force_update ();

      if (error_trap_pop () != 0)
        critical ("Wnck.Screen.force_update() caused a XError");

      screen.window_manager_changed.connect_after (window_manager_changed);
      screen.window_closed.connect_after (handle_window_closed);

      message ("Window-manager: %s", screen.get_window_manager_name ());
    }

    static void window_manager_changed (Wnck.Screen screen) {
      error_trap_push ();

      screen.force_update ();

      if (error_trap_pop () != 0)
        critical ("Wnck.Screen.force_update() caused a XError");

      warning ("Window-manager changed: %s", screen.get_window_manager_name ());
    }

    static void handle_window_closed (Wnck.Window window) {
      if (delayed_focus_timer_id > 0U && delayed_focus_xid == window.get_xid ()) {
        GLib.Source.remove (delayed_focus_timer_id);
        delayed_focus_timer_id = 0U;
        delayed_focus_xid = 0UL;
      }
    }

    /**
     * Adds a list of applications whose windows count as those of an
     * application, as when BAMF splits the windows of one program across
     * applications without a desktop file. Each dock's item tracking the
     * application adds its own list, which is kept so later changes apply.
     *
     * @param app the application
     * @param merged the applications merged into it
     */
    public static void add_merged_applications (Bamf.Application app, Gee.List<Bamf.Application> merged) {
      if (merged_applications == null)
        merged_applications = new Gee.HashMap<Bamf.Application, Gee.ArrayList<Gee.List<Bamf.Application>>> ();

      var lists = merged_applications[app];
      if (lists == null) {
        lists = new Gee.ArrayList<Gee.List<Bamf.Application>> ();
        merged_applications[app] = lists;
      }

      if (!lists.contains (merged))
        lists.add (merged);
    }

    /**
     * Removes a list added with {@link add_merged_applications}, leaving the
     * lists of other docks' items.
     *
     * @param app the application
     * @param merged the list that was added for it
     */
    public static void remove_merged_applications (Bamf.Application app, Gee.List<Bamf.Application> merged) {
      var lists = (merged_applications != null ? merged_applications[app] : null);
      if (lists == null)
        return;

      lists.remove (merged);
      if (lists.is_empty)
        merged_applications.unset (app);
    }

    // The windows of an application and of the applications merged into it,
    // counting each application once when several docks merged the same one
    static Array<uint32>? get_xids (Bamf.Application app) {
      Array<uint32>? xids = app.get_xids ();

      var lists = (merged_applications != null ? merged_applications[app] : null);
      if (lists == null)
        return xids;

      // Created for the first merged application only, as most items merge
      // none
      Gee.HashSet<Bamf.Application>? counted = null;

      foreach (var merged in lists) {
        foreach (var other in merged) {
          if (counted == null) {
            counted = new Gee.HashSet<Bamf.Application> ();
            counted.add (app);
          }

          if (!counted.add (other))
            continue;

          Array<uint32>? other_xids = other.get_xids ();
          if (other_xids == null)
            continue;

          if (xids == null)
            xids = new Array<uint32> ();

          foreach (uint32 xid in other_xids)
            xids.append_val (xid);
        }
      }

      return xids;
    }

    public static unowned Gdk.Pixbuf? get_app_icon (Bamf.Application app)
    {
      unowned Gdk.Pixbuf? pbuf = null;

      Array<uint32>? xids = get_xids (app);

      warn_if_fail (xids != null);

      error_trap_push ();

      for (var i = 0; xids != null && i < xids.length && pbuf == null; i++) {
        unowned Wnck.Window window = get_wnck_window (xids.index (i));
        if (window == null)
          continue;

        pbuf = window.get_icon ();
        if (window.get_icon_is_fallback ())
          pbuf = null;
      }

      if (error_trap_pop () != 0)
        critical ("get_app_icon() for '%s' caused a XError", app.get_name ());

      return pbuf;
    }

    public static unowned Gdk.Pixbuf? get_window_icon (Bamf.Window window)
    {
      unowned Wnck.Window w = get_wnck_window (window.get_xid ());
      unowned Gdk.Pixbuf? pbuf = null;

      warn_if_fail (w != null);

      if (w == null)
        return null;

      error_trap_push ();

      pbuf = w.get_icon ();
      if (w.get_icon_is_fallback ())
        pbuf = null;

      if (error_trap_pop () != 0)
        critical ("get_window_icon() for '%s' caused a XError", window.get_name ());

      return pbuf;
    }

    /**
     * Gets the WM_CLASS instance and class names of a window, or null for
     * both if the window is unknown.
     */
    public static void get_window_class (Bamf.Window window, out string? instance_name, out string? class_name) {
      var xid = window.get_xid ();
      unowned Wnck.Window? w = get_wnck_window (xid);

      if (w != null) {
        instance_name = w.get_class_instance_name ();
        class_name = w.get_class_group_name ();
        if (instance_name != null || class_name != null)
          return;
      }

      // Wnck can lag BAMF, missing the window or its class, and forcing an
      // update cannot help before Plank reads the X event, so ask the X
      // server, which already has both
      get_window_class_from_server (xid, out instance_name, out class_name);
    }

    static void get_window_class_from_server (ulong xid, out string? instance_name, out string? class_name) {
      instance_name = null;
      class_name = null;

      unowned Gdk.X11.Display? gdk_display = Gdk.Display.get_default () as Gdk.X11.Display;
      if (gdk_display == null)
        return;

      unowned X.Display display = gdk_display.get_xdisplay ();

      X.Atom actual_type;
      int actual_format;
      ulong nitems, bytes_after;
      void* prop_data;

      error_trap_push ();
      var status = display.get_window_property ((X.Window) xid, X.XA_WM_CLASS, 0, 1024, false, X.XA_STRING,
                                                 out actual_type, out actual_format,
                                                 out nitems, out bytes_after, out prop_data);
      error_trap_pop ();

      if (status != X.Success || prop_data == null)
        return;

      // WM_CLASS holds the instance and then the class name, each ending in a
      // NUL, and Xlib adds one more NUL after the data
      if (actual_type == X.XA_STRING && actual_format == 8 && nitems > 0) {
        unowned string instance = (string) prop_data;
        instance_name = instance;

        if ((ulong) (instance.length + 1) < nitems)
          class_name = (string) ((char*) prop_data + instance.length + 1);
      }

      X.free (prop_data);
    }

    public static Gdk.Pixbuf? get_window_thumbnail (Bamf.Window window)
    {
      unowned Wnck.Window w = get_wnck_window (window.get_xid ());

      warn_if_fail (w != null);

      if (w == null)
        return null;

      var x11_display = Gdk.Display.get_default () as Gdk.X11.Display;
      if (x11_display == null) {
        return null;
      }

      // No early returns between push and pop: a leaked trap silently
      // swallows every subsequent X error process-wide
      error_trap_push ();

      Gdk.Pixbuf? thumbnail = null;

      var xwindow = w.get_xid ();
      var gdk_window = new Gdk.X11.Window.foreign_for_display (x11_display, xwindow);

      if (gdk_window != null) {
        int win_width = gdk_window.get_width ();
        int win_height = gdk_window.get_height ();

        if (win_width >= 48 && win_height >= 48) {
          thumbnail = Gdk.pixbuf_get_from_window (gdk_window, 0, 0, win_width, win_height);
        }
      }

      if (error_trap_pop () != 0)
        warning ("get_window_thumbnail() for '%s' caused a XError", window.get_name ());

      return thumbnail;
    }

    /**
     * Whether a window is on a workspace, as the dock counts it for Restrict
     * to Workspace, window dodging and preview captures. On a workspace with
     * viewports that means in its current viewport; on any other, pinned and
     * sticky windows are on every workspace.
     *
     * @param window the window
     * @param workspace the workspace
     * @return whether the window is on the workspace
     */
    public static bool window_is_on_workspace (Wnck.Window window, Wnck.Workspace workspace) {
      // A sticky window stays in place as the viewport scrolls, so
      // is_in_viewport () already counts it in the current viewport
      if (workspace.is_virtual ())
        return window.is_in_viewport (workspace);

      // Wnck leaves sticky to the viewport, but window managers like
      // Cinnamon's show sticky windows on every workspace, as
      // window_is_on_active_viewport and center_and_focus_window already
      // assume; is_on_workspace () covers pinned
      return (window.is_sticky () || window.is_on_workspace (workspace));
    }

    /**
     * Whether a window is visible on a workspace: not hidden, as minimized
     * windows are, and on the workspace as the dock counts it. Like Wnck's
     * is_visible_on_workspace (), with window_is_on_workspace ()'s test.
     *
     * @param window the window
     * @param workspace the workspace
     * @return whether the window is visible on the workspace
     */
    public static bool window_is_visible_on_workspace (Wnck.Window window, Wnck.Workspace workspace) {
      return ((window.get_state () & Wnck.WindowState.HIDDEN) == 0
              && window_is_on_workspace (window, workspace));
    }

    /**
     * Whether a window is on a monitor, judged by its center as
     * window_on_monitor () does.
     *
     * @param window the window
     * @param monitor the monitor, in device pixels like Wnck's geometry
     * @return whether the window is on the monitor
     */
    public static bool window_is_on_monitor (Wnck.Window window, Gdk.Rectangle monitor) {
      Gdk.Rectangle geo = {};
      window.get_geometry (out geo.x, out geo.y, out geo.width, out geo.height);

      return window_on_monitor (geo, monitor);
    }

    // Whether a window is on the monitor a dock is restricted to, which any
    // window is when there is none
    static bool window_in_monitor_scope (Wnck.Window window, Gdk.Rectangle? monitor) {
      return (monitor == null || window_is_on_monitor (window, monitor));
    }

    public static bool has_maximized_window (Bamf.Application app) {
      Array<uint32>? xids = get_xids (app);

      warn_if_fail (xids != null);

      for (var i = 0; xids != null && i < xids.length; i++) {
        unowned Wnck.Window window = get_wnck_window (xids.index (i));
        if (window != null && window.is_maximized ())
          return true;
      }

      return false;
    }

    public static bool has_minimized_window (Bamf.Application app) {
      Array<uint32>? xids = get_xids (app);

      warn_if_fail (xids != null);

      for (var i = 0; xids != null && i < xids.length; i++) {
        unowned Wnck.Window window = get_wnck_window (xids.index (i));
        if (window != null && window.is_minimized ())
          return true;
      }

      return false;
    }

    public static bool has_window_on_workspace (Bamf.Application app, Wnck.Workspace workspace, Gdk.Rectangle? monitor = null) {
      foreach (unowned Wnck.Window window in get_ordered_window_stack (app, monitor)) {
        if (window == null || window.is_skip_tasklist ())
          continue;

        if (window_is_on_workspace (window, workspace))
          return true;
      }

      return false;
    }

    public static int window_on_workspace_count (Bamf.Application app, Wnck.Workspace workspace, Gdk.Rectangle? monitor = null) {
      int window_count = 0;

      foreach (unowned Wnck.Window window in get_ordered_window_stack (app, monitor)) {
        if (window == null || window.is_skip_tasklist ())
          continue;

        if (window_is_on_workspace (window, workspace))
          window_count += 1;
      }

      return window_count;
    }

    public static bool has_window (Bamf.Application app, Gdk.Rectangle? monitor = null) {
      foreach (unowned Wnck.Window window in get_ordered_window_stack (app, monitor)) {
        if (window != null && !window.is_skip_tasklist ()) {
          return true;
        }
      }

      return false;
    }

    public static int window_count (Bamf.Application app, Gdk.Rectangle? monitor = null) {
      int window_count = 0;

      foreach (unowned Wnck.Window window in get_ordered_window_stack (app, monitor)) {
        if (window != null && !window.is_skip_tasklist ()) {
          window_count += 1;
        }
      }

      return window_count;
    }

    public static Array<uint32> get_app_xids_on_workspace (Bamf.Application? app) {
      Array<uint32> xids = new Array<uint32> ();

      warn_if_fail (app != null);

      if (app == null)
        return xids;

      unowned Wnck.Workspace? active_workspace = get_wnck_screen ().get_active_workspace ();
      Array<uint32> app_xids = get_xids (app);

      if (active_workspace == null) {
        return app_xids;
      }

      foreach (uint32 xid in app_xids) {
        unowned Wnck.Window? window = get_wnck_window (xid);

        if (window == null)
          continue;

        if (window_is_on_workspace (window, active_workspace))
          xids.append_val (xid);
      }

      return xids;
    }

    public static bool update_icon_regions (Bamf.Application app, Gdk.Rectangle rect, Gdk.Rectangle? monitor = null) {
      Array<uint32>? xids = get_xids (app);

      // An application that has just closed can already be gone from BAMF,
      // leaving no windows to update, which is no cause for a warning, nor
      // for trying again
      if (xids == null) {
        debug ("Failed to get xids to update icon regions");
        return true;
      }

      // BAMF xids can lag the server, and pre-43 libwnck does not trap
      // set_icon_geometry internally, so guard the whole loop
      error_trap_push ();

      // A window Wnck doesn't know yet, while it lags BAMF, misses the
      // region, which the result reports. One off the given monitor is left
      // for a dock on its own monitor, and counts as done
      var complete = true;
      for (var i = 0; i < xids.length; i++) {
        unowned Wnck.Window window = get_wnck_window (xids.index (i));
        if (window == null)
          complete = false;
        else if (window_in_monitor_scope (window, monitor))
          window.set_icon_geometry (rect.x, rect.y, rect.width, rect.height);
      }

      error_trap_pop_ignored ();
      return complete;
    }

    public static void close_window (Bamf.Window window, uint32 event_time) {
      unowned Wnck.Window? wnck_window = get_wnck_window (window.get_xid ());

      warn_if_fail (wnck_window != null);

      if (wnck_window == null)
        return;

      wnck_window.close (event_time);
    }

    public static void close_all (Bamf.Application app, uint32 event_time, Gdk.Rectangle? monitor = null) {
      Array<uint32>? xids = get_xids (app);

      warn_if_fail (xids != null);

      for (var i = 0; xids != null && i < xids.length; i++) {
        unowned Wnck.Window window = get_wnck_window (xids.index (i));
        if (window != null && !window.is_skip_tasklist () && window_in_monitor_scope (window, monitor))
          window.close (event_time);
      }
    }

    public static void close_all_in_workspace (Bamf.Application app, uint32 event_time, Gdk.Rectangle? monitor = null) {
      Array<uint32>? xids = get_xids (app);

      warn_if_fail (xids != null);

      unowned Wnck.Workspace? active_workspace = get_wnck_screen ().get_active_workspace ();

      warn_if_fail (active_workspace != null);

      if (active_workspace == null)
        return;

      for (var i = 0; xids != null && i < xids.length; i++) {
        unowned Wnck.Window window = get_wnck_window (xids.index (i));
        if (window != null && !window.is_skip_tasklist () && window_is_on_workspace (window, active_workspace)
            && window_in_monitor_scope (window, monitor))
          window.close (event_time);
      }
    }

    public static void focus_window (Bamf.Window window, uint32 event_time, bool bring_to_current = false) {
      unowned Wnck.Window w = get_wnck_window (window.get_xid ());

      warn_if_fail (w != null);

      if (w == null)
        return;

      center_and_focus_window (w, event_time, bring_to_current);
    }

    static void focus_window_by_xid (uint32 xid, uint32 event_time) {
      unowned Wnck.Window w = get_wnck_window (xid);

      warn_if_fail (w != null);

      if (w == null)
        return;

      center_and_focus_window (w, event_time);
    }

    static int find_active_xid_index (Array<uint32>? xids) {
      var i = 0;
      for ( ; xids != null && i < xids.length; i++) {
        unowned Wnck.Window? window = get_wnck_window (xids.index (i));
        if (window != null && window.is_active ())
          break;
      }
      return i;
    }

    // The windows scrolling on an item cycles through
    static Array<uint32>? get_focus_cycle_xids (Bamf.Application app, bool focus_workspace, Gdk.Rectangle? monitor) {
      Array<uint32>? xids = focus_workspace ? get_app_xids_on_workspace (app) : get_xids (app);

      if (xids == null || monitor == null)
        return xids;

      var xids_on_monitor = new Array<uint32> ();
      foreach (uint32 xid in xids) {
        unowned Wnck.Window? window = get_wnck_window (xid);
        if (window != null && window_is_on_monitor (window, monitor))
          xids_on_monitor.append_val (xid);
      }

      return xids_on_monitor;
    }

    public static void focus_previous (Bamf.Application app, uint32 event_time, bool focus_workspace, Gdk.Rectangle? monitor = null) {
      Array<uint32>? xids = get_focus_cycle_xids (app, focus_workspace, monitor);

      warn_if_fail (xids != null);

      if (xids == null || xids.length == 0)
        return;

      var i = find_active_xid_index (xids);
      i = i < xids.length ? i - 1 : 0;

      if (i < 0)
        i = (int) xids.length - 1;

      focus_window_by_xid (xids.index (i), event_time);
    }

    public static void focus_next (Bamf.Application app, uint32 event_time, bool focus_workspace, Gdk.Rectangle? monitor = null) {
      Array<uint32>? xids = get_focus_cycle_xids (app, focus_workspace, monitor);

      warn_if_fail (xids != null);

      if (xids == null || xids.length == 0)
        return;

      var i = find_active_xid_index (xids);
      i = i < xids.length ? i + 1 : 0;

      if (i == xids.length)
        i = 0;

      focus_window_by_xid (xids.index (i), event_time);
    }

    public static void minimize (Bamf.Application app) {
      var windows_to_minimize = new Gee.ArrayList<unowned Wnck.Window> ();

      foreach (unowned Wnck.Window window in get_ordered_window_stack (app)) {
        if (!window.is_minimized () && window_is_on_active_viewport (window)) {
          windows_to_minimize.add (window);
        }
      }

      process_windows (windows_to_minimize, PendingActionType.MINIMIZE, 0);
    }

    public static void restore (Bamf.Application app, uint32 event_time) {
      var stack = get_ordered_window_stack (app);
      stack.reverse ();

      var windows_to_restore = new Gee.ArrayList<unowned Wnck.Window> ();

      foreach (unowned Wnck.Window window in stack) {
        if (window.is_minimized () && window_is_on_active_viewport (window)) {
          windows_to_restore.add (window);
        }
      }

      process_windows (windows_to_restore, PendingActionType.UNMINIMIZE, event_time);
    }

    public static void maximize (Bamf.Application app) {
      foreach (unowned Wnck.Window window in get_ordered_window_stack (app))
        if (!window.is_maximized ())
          window.maximize ();
    }

    public static void unmaximize (Bamf.Application app) {
      foreach (unowned Wnck.Window window in get_ordered_window_stack (app))
        if (window.is_maximized ())
          window.unmaximize ();
    }

    public static GLib.List<unowned Wnck.Window> get_ordered_window_stack (Bamf.Application app, Gdk.Rectangle? monitor = null) {
      var windows = new GLib.List<unowned Wnck.Window> ();

      Array<uint32>? xids = get_xids (app);

      if (xids == null) {
        debug ("Failed to get xids for %s", app.get_name ());
        return windows;
      }

      unowned GLib.List<Wnck.Window> stack = get_wnck_screen ().get_windows_stacked ();

      foreach (unowned Wnck.Window window in stack)
        for (var j = 0; j < xids.length; j++)
          if (xids.index (j) == window.get_xid () && window_in_monitor_scope (window, monitor))
            windows.append (window);

      return windows;
    }

    public static void smart_focus (Bamf.Application app, uint32 event_time, bool bring_to_current = false,
                                    Gdk.Rectangle? monitor = null) {
      // Restricted to a monitor, the windows elsewhere are left alone, as
      // if the application had only those on the monitor
      var windows = get_ordered_window_stack (app, monitor);

      var not_in_viewport = true;
      var urgent = false;

      foreach (unowned Wnck.Window window in windows) {
        if (!window.is_skip_tasklist () && window_is_on_active_viewport (window))
          not_in_viewport = false;
        if (window.needs_attention ())
          urgent = true;
      }

      // Focus off-viewport window if it needs attention
      if (not_in_viewport || urgent) {
        foreach (unowned Wnck.Window window in windows) {
          if (urgent && !window.needs_attention ())
            continue;

          if (!window.is_skip_tasklist ()) {
            intelligent_focus_off_viewport_window (window, windows, event_time, bring_to_current);
            return;
          }
        }
      }

      // Unminimize minimized windows if there is one or more
      foreach (unowned Wnck.Window window in windows) {
        if (window.is_minimized () && window_is_on_active_viewport (window)) {
          var windows_to_unminimize = new Gee.ArrayList<unowned Wnck.Window> ();
          foreach (unowned Wnck.Window w in windows)
            if (w.is_minimized () && window_is_on_active_viewport (w))
              windows_to_unminimize.add (w);
          process_windows (windows_to_unminimize, PendingActionType.UNMINIMIZE, event_time);
          return;
        }
      }

      // Minimize all windows if this application owns the active window
      foreach (unowned Wnck.Window window in windows) {
        if ((window.is_active () && window_is_on_active_viewport (window))
            || window == window.get_screen ().get_active_window ()) {
          var windows_to_minimize = new Gee.ArrayList<unowned Wnck.Window> ();
          foreach (unowned Wnck.Window w in windows)
            if (!w.is_minimized () && window_is_on_active_viewport (w) && w.get_window_type () != Wnck.WindowType.DOCK)
              windows_to_minimize.add (w);
          process_windows (windows_to_minimize, PendingActionType.MINIMIZE, 0);
          return;
        }
      }

      // Get all windows on the current workspace in the foreground
      foreach (unowned Wnck.Window window in windows) {
        if (window_is_on_active_viewport (window)) {
          var windows_to_focus = new Gee.ArrayList<unowned Wnck.Window> ();
          foreach (unowned Wnck.Window w in windows)
            if (window_is_on_active_viewport (w))
              windows_to_focus.add (w);
          process_windows (windows_to_focus, PendingActionType.CENTER_AND_FOCUS, event_time);
          return;
        }
      }

      // Focus most-top window and all others on its workspace
      intelligent_focus_off_viewport_window (windows.nth_data (0), windows, event_time, bring_to_current);
    }

    static void intelligent_focus_off_viewport_window (Wnck.Window? targetWindow,
                                                       GLib.List<unowned Wnck.Window> additional_windows, uint32 event_time,
                                                       bool bring_to_current = false) {
      if (targetWindow == null) {
        return;
      }

      // Bring only the target window to the current workspace, the others stay put
      if (bring_to_current) {
        center_and_focus_window (targetWindow, event_time, true);
        return;
      }

      // Reverse a copy: reversing the caller's list in place would leave it
      // pointing at a single node, leaking the rest when it is freed
      var stack = additional_windows.copy ();
      stack.reverse ();

      var windows_to_focus = new Gee.ArrayList<unowned Wnck.Window> ();
      foreach (unowned Wnck.Window window in stack) {
        if (window == targetWindow)
          continue;
        if (!window.is_minimized () && windows_share_viewport (targetWindow, window)) {
          windows_to_focus.add (window);
        }
      }

      // Focus the additional windows first, then the target window
      uint window_count = additional_windows.length ();

      if (windows_to_focus.size > 0) {
        process_windows (windows_to_focus, PendingActionType.CENTER_AND_FOCUS, event_time);

        // Queue target window focus after the other windows
        var target_list = new Gee.ArrayList<unowned Wnck.Window> ();
        target_list.add (targetWindow);
        process_windows (target_list, PendingActionType.CENTER_AND_FOCUS, event_time);

        // Queue schedule_delayed_focus to run after focus operations
        var delayed_list = new Gee.ArrayList<ulong> ();
        delayed_list.add (targetWindow.get_xid ());
        queue_operation (new PendingOperation (PendingActionType.SCHEDULE_DELAYED_FOCUS, delayed_list, event_time, window_count));
      } else {
        center_and_focus_window (targetWindow, event_time);
        schedule_delayed_focus (targetWindow, window_count, event_time);
      }
    }

    /**
     * Schedule a delayed focus activation for the target window.
     *
     * This is a workaround for Compiz and other compositing window managers
     * that may not properly bring the target window to front when multiple
     * windows are focused in quick succession. By delaying the final focus
     * activation, we give the window manager time to process the previous
     * focus changes before activating the target window again.
     *
     * Uses XID instead of window reference to avoid use-after-free in timeout.
     */
    static void schedule_delayed_focus (Wnck.Window targetWindow, uint window_count, uint32 event_time) {
      if (window_count <= 1)
        return;

      // Cancel any pending delayed focus
      if (delayed_focus_timer_id > 0U) {
        GLib.Source.remove (delayed_focus_timer_id);
        delayed_focus_timer_id = 0U;
      }

      // Store XID instead of window reference - safe to use in timeout
      delayed_focus_xid = targetWindow.get_xid ();
      // The _full variant owns the closure, which holds event_time, rather
      // than letting it be freed when this returns
      delayed_focus_timer_id = Gdk.threads_add_timeout_full (GLib.Priority.DEFAULT, VIEWPORT_CHANGE_DELAY, () => {
        delayed_focus_timer_id = 0U;
        // Look up window by XID - returns null if window was closed
        unowned Wnck.Window? w = get_wnck_window (delayed_focus_xid);
        if (w != null) {
          w.activate (event_time);
        }
        delayed_focus_xid = 0UL;
        return false;
      });
    }

    static bool windows_share_viewport (Wnck.Window? first, Wnck.Window? second) {
      if (first == null || second == null)
        return false;

      unowned Wnck.Workspace wksp = first.get_workspace ();
      if (wksp == null)
        wksp = second.get_workspace ();

      if (wksp == null)
        return false;

      Gdk.Rectangle firstGeo = {};
      Gdk.Rectangle secondGeo = {};

      first.get_geometry (out firstGeo.x, out firstGeo.y, out firstGeo.width, out firstGeo.height);
      second.get_geometry (out secondGeo.x, out secondGeo.y, out secondGeo.width, out secondGeo.height);

      firstGeo.x += wksp.get_viewport_x ();
      firstGeo.y += wksp.get_viewport_y ();

      secondGeo.x += wksp.get_viewport_x ();
      secondGeo.y += wksp.get_viewport_y ();

      var viewportWidth = first.get_screen ().get_width ();
      var viewportHeight = first.get_screen ().get_height ();

      var firstViewportX = ((firstGeo.x + firstGeo.width / 2) / viewportWidth) * viewportWidth;
      var firstViewportY = ((firstGeo.y + firstGeo.height / 2) / viewportHeight) * viewportHeight;

      Gdk.Rectangle viewpRect = { firstViewportX, firstViewportY, viewportWidth, viewportHeight };
      return viewpRect.intersect (secondGeo, null);
    }

    static bool window_is_on_active_viewport (Wnck.Window window) {
      if (window.is_pinned () || window.is_sticky ())
        return true;
      unowned Wnck.Workspace? active_workspace = window.get_screen ().get_active_workspace ();
      return active_workspace != null && window.is_in_viewport (active_workspace);
    }

    static void center_and_focus_window (Wnck.Window w, uint32 event_time, bool bring_to_current = false) {
      unowned Wnck.Workspace? workspace = w.get_workspace ();
      unowned Wnck.Workspace? active_workspace = w.get_screen ().get_active_workspace ();

      if (!w.is_pinned () && !w.is_sticky () && workspace != null && active_workspace != null && workspace != active_workspace) {
        if (bring_to_current)
          w.move_to_workspace (active_workspace);
        else
          workspace.activate (event_time);
      }

      if (w.is_minimized ())
        w.unminimize (event_time);

      w.activate_transient (event_time);
    }

    public static Gdk.Rectangle get_easy_geometry (Wnck.Window w) {
      Gdk.Rectangle geo = {};

      w.get_geometry (out geo.x, out geo.y, out geo.width, out geo.height);

      return geo;
    }
  }
}
