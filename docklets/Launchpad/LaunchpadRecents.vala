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
}
