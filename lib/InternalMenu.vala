//
// Copyright (C) 2027 Plank Reloaded Developers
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

namespace Plank {
  /**
   * Finds the applications menu to show, by the name of its file. The names
   * differ between desktops, which put a prefix of their own before
   * "applications.menu", usually the one in XDG_MENU_PREFIX. Without a desktop,
   * or one that says, any installed menu beats none. Testable in isolation.
   *
   * @param own the desktop's own prefix, or null if it has none that is known
   * @param own_first whether that comes before the one in XDG_MENU_PREFIX
   * @param prefix what XDG_MENU_PREFIX is set to, or null
   * @param config_dirs the folders to look for menus in, in order
   * @return the file's name, which GMenu.Tree finds too. It is
   *   "applications.menu" for the one by XDG_MENU_PREFIX, which GMenu adds
   *   itself, and when there is no menu
   */
  public static string find_applications_menu (string? own, bool own_first, string? prefix, string[] config_dirs) {
    const string MENU = "applications.menu";
    const string[] PREFIXES = { "gnome-", "xfce-", "plasma-", "mate-", "cinnamon-", "lxde-", "lxqt-" };

    if (own != null && own_first && menu_exists (own + MENU, config_dirs))
      return own + MENU;

    if ((prefix != null && menu_exists (prefix + MENU, config_dirs)) || menu_exists (MENU, config_dirs))
      return MENU;

    if (own != null && menu_exists (own + MENU, config_dirs))
      return own + MENU;

    foreach (unowned string other in PREFIXES)
      if (menu_exists (other + MENU, config_dirs))
        return other + MENU;

    return MENU;
  }

  static bool menu_exists (string name, string[] config_dirs) {
    foreach (unowned string dir in config_dirs)
      if (FileUtils.test (Path.build_filename (dir, "menus", name), FileTest.EXISTS))
        return true;

    return false;
  }
}
