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
  public class LaunchpadPreferences : DockItemPreferences {
    // More would leave the names hard to read
    public const int MAX_TRANSPARENCY = 90;

    [Description (nick = "group-by-category", blurb = "Show applications in groups by category until one searches.")]
    public bool GroupByCategory { get; set; default = true; }

    [Description (nick = "transparency", blurb = "How much of the desktop shows through, in percent.")]
    public int Transparency { get; set; default = 25; }

    [Description (nick = "custom-icon", blurb = "An icon to show instead of the Launchpad icon.")]
    public string CustomIcon { get; set; default = ""; }

    public LaunchpadPreferences.with_file (GLib.File file) {
      base.with_file (file);
    }

    protected override void reset_properties () {
      base.reset_properties ();
      GroupByCategory = true;
      Transparency = 25;
      CustomIcon = "";
    }

    // A value edited in by hand is brought to one the slider offers
    protected override void verify (string prop) {
      base.verify (prop);

      if (prop == "Transparency" && (Transparency < 0 || Transparency > MAX_TRANSPARENCY))
        Transparency = Transparency.clamp (0, MAX_TRANSPARENCY);
    }
  }
}
