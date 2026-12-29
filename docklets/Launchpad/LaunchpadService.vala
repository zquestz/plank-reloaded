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
   */
  [DBus (name = "net.launchpad.plank.Launchpad")]
  public class LaunchpadService : GLib.Object {
    const string BUS_NAME = "net.launchpad.plank.Launchpad";
    const string OBJECT_PATH = "/net/launchpad/plank/Launchpad";

    static LaunchpadService? instance = null;
    static LaunchpadWindow? window = null;

    /**
     * The one launchpad all Launchpad items share.
     */
    [DBus (visible = false)]
    public static LaunchpadWindow get_window () {
      if (window == null)
        window = new LaunchpadWindow ();

      return window;
    }

    /**
     * Serves the shortcut from now on. With several Plank processes, the
     * first one does.
     */
    [DBus (visible = false)]
    public static void start () {
      if (instance != null)
        return;

      instance = new LaunchpadService ();
      GLib.Bus.own_name (GLib.BusType.SESSION, BUS_NAME, GLib.BusNameOwnerFlags.NONE,
                         (GLib.BusAcquiredCallback) export);
    }

    static void export (GLib.DBusConnection connection, string name) {
      try {
        connection.register_object (OBJECT_PATH, instance);
      } catch (GLib.IOError e) {
        warning ("Launchpad: could not export the D-Bus service: %s", e.message);
      }
    }

    public void toggle () throws GLib.DBusError, GLib.IOError {
      get_window ().toggle (0);
    }
  }
}
