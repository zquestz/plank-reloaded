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
}
