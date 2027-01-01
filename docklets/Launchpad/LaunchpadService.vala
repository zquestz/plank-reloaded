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

namespace Docky {
  /**
   * Lets a global shortcut open the launchpad:
   * gdbus call --session --dest net.launchpad.plank.Launchpad
   *   --object-path /net/launchpad/plank/Launchpad
   *   --method net.launchpad.plank.Launchpad.Toggle
   *
   * It runs while a Launchpad item is on a dock. The items share one
   * launchpad, which shows the settings of the item that opened it.
   */
  [DBus (name = "net.launchpad.plank.Launchpad")]
  public class LaunchpadService : GLib.Object {
    const string BUS_NAME = "net.launchpad.plank.Launchpad";
    const string OBJECT_PATH = "/net/launchpad/plank/Launchpad";

    // The items on a dock, in the order they joined one
    static GLib.List<unowned LaunchpadDockItem> items = null;
    static LaunchpadService? instance = null;
    static LaunchpadWindow? window = null;
    // The applications used last, recorded while the service runs, whether
    // or not the launchpad was shown yet
    static LaunchpadRecents? recents = null;
    // Seconds after the service starts, when the docks have settled
    const uint PREPARE_DELAY = 5;
    static uint prepare_timer_id = 0U;
    static uint bus_owner_id = 0U;
    static uint registration_id = 0U;
    static GLib.DBusConnection? connection = null;
    // The item whose settings the launchpad shows and changes
    static unowned LaunchpadDockItem? owner = null;
    // The launchpad's settings are being set from the owner's
    static bool applying = false;

    /**
     * Counts an item that joined a dock. The first one starts the service.
     */
    [DBus (visible = false)]
    public static void register (LaunchpadDockItem item) {
      items.append (item);
      if (instance == null)
        start ();
    }

    /**
     * Forgets an item that left its dock. After the last one the shortcut
     * no longer opens the launchpad and the applications used last are no
     * longer recorded.
     */
    [DBus (visible = false)]
    public static void unregister (LaunchpadDockItem item) {
      items.remove (item);
      if (owner == item) {
        owner = null;
        if (window != null)
          window.hide ();
      }

      if (items.length () == 0)
        stop ();
    }

    /**
     * Opens the launchpad with the item's settings, or closes it.
     *
     * @param item the item that asks for it
     * @param event_time the time of the event that asked for it, or 0
     */
    [DBus (visible = false)]
    public static void toggle_for (LaunchpadDockItem item, uint32 event_time) {
      if (instance == null)
        return;

      unowned LaunchpadWindow launchpad = get_window ();
      if (!launchpad.visible) {
        owner = item;
        apply_settings ();
      }

      launchpad.toggle (event_time);
    }

    /**
     * Shows a change made to an item's settings on the dock, if the
     * launchpad has that item's settings.
     */
    [DBus (visible = false)]
    public static void settings_changed (LaunchpadDockItem item) {
      if (item == owner)
        apply_settings ();
    }

    static unowned LaunchpadWindow get_window () {
      if (window == null) {
        window = new LaunchpadWindow (recents);
        window.notify["grouped"].connect (window_settings_changed);
        window.notify["transparency"].connect (window_settings_changed);
      }

      return window;
    }

    static void apply_settings () {
      if (owner == null || window == null)
        return;

      unowned LaunchpadPreferences prefs = owner.prefs;
      applying = true;
      window.grouped = prefs.GroupByCategory;
      window.transparency = prefs.Transparency;
      applying = false;
    }

    // Changed in the launchpad: kept in the settings of its item alone
    static void window_settings_changed () {
      if (applying || owner == null)
        return;

      unowned LaunchpadPreferences prefs = owner.prefs;
      if (prefs.GroupByCategory != window.grouped)
        prefs.GroupByCategory = window.grouped;
      if (prefs.Transparency != window.transparency)
        prefs.Transparency = window.transparency;
    }

    // With several Plank processes, the first one serves the shortcut
    static void start () {
      instance = new LaunchpadService ();
      recents = new LaunchpadRecents ();
      // Methods, not lambdas: Vala compares a lambda passed here against NULL,
      // and GCC warns that the comparison is always false
      bus_owner_id = GLib.Bus.own_name (GLib.BusType.SESSION, BUS_NAME, GLib.BusNameOwnerFlags.NONE,
                                        (GLib.BusAcquiredCallback) export);

      unowned GLib.Application? app = GLib.Application.get_default ();
      if (app != null)
        app.shutdown.connect (handle_shutdown);

      prepare_timer_id = GLib.Timeout.add_seconds (PREPARE_DELAY, prepare);
    }

    // Makes the launchpad before it is first opened, as the first item has it
    static bool prepare () {
      prepare_timer_id = 0U;

      unowned LaunchpadWindow launchpad = get_window ();
      if (owner == null) {
        owner = items.data;
        apply_settings ();
      }
      launchpad.prepare_later ();

      return GLib.Source.REMOVE;
    }

    // Plank quits without taking its docks down, so the items never leave
    // them and stop () doesn't run
    static void handle_shutdown () {
      if (recents != null)
        recents.flush ();
    }

    static void export (GLib.DBusConnection bus, string name) {
      if (instance == null)
        return;

      try {
        registration_id = bus.register_object (OBJECT_PATH, instance);
        connection = bus;
      } catch (GLib.IOError e) {
        warning ("Launchpad: could not export the D-Bus service: %s", e.message);
        // Holding the name without the object would keep another process
        // from serving the shortcut
        if (bus_owner_id > 0U) {
          GLib.Bus.unown_name (bus_owner_id);
          bus_owner_id = 0U;
        }
      }
    }

    static void stop () {
      if (connection != null && registration_id > 0U)
        connection.unregister_object (registration_id);
      registration_id = 0U;
      connection = null;

      if (bus_owner_id > 0U) {
        GLib.Bus.unown_name (bus_owner_id);
        bus_owner_id = 0U;
      }

      unowned GLib.Application? app = GLib.Application.get_default ();
      if (app != null)
        app.shutdown.disconnect (handle_shutdown);

      if (prepare_timer_id > 0U) {
        GLib.Source.remove (prepare_timer_id);
        prepare_timer_id = 0U;
      }

      if (window != null) {
        window.notify["grouped"].disconnect (window_settings_changed);
        window.notify["transparency"].disconnect (window_settings_changed);
        window.shut_down ();
        window.destroy ();
        window = null;
      }

      if (recents != null) {
        recents.stop ();
        recents = null;
      }

      owner = null;
      instance = null;
    }

    // The shortcut opens the launchpad with the settings of the first item
    public void toggle () throws GLib.DBusError, GLib.IOError {
      if (items != null)
        toggle_for (items.data, 0);
    }
  }
}
