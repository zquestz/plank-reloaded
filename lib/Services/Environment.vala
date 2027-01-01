//
// Copyright (C) 2015 Rico Tzschichholz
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
  public enum XdgSessionClass {
    USER,
    GREETER,
    LOCK_SCREEN,
    BACKGROUND;

    public static XdgSessionClass from_string (string s) {
      XdgSessionClass result;

      switch (s.down ()) {
      default:
      case "user": result = XdgSessionClass.USER; break;
      case "greeter": result = XdgSessionClass.GREETER; break;
      case "lock-screen": result = XdgSessionClass.LOCK_SCREEN; break;
      case "background": result = XdgSessionClass.BACKGROUND; break;
      }

      return result;
    }
  }

  [Flags]
  public enum XdgSessionDesktop {
    UNKNOWN = 0,
    GNOME = 1 << 0,
    KDE = 1 << 1,
    LXDE = 1 << 2,
    MATE = 1 << 3,
    RAZOR = 1 << 4,
    ROX = 1 << 5,
    TDE = 1 << 6,
    UNITY = 1 << 7,
    XFCE = 1 << 8,
    EDE = 1 << 9,
    CINNAMON = 1 << 10,
    PANTHEON = 1 << 11,
    DDE = 1 << 12,
    ENDLESS = 1 << 13,
    OLD = 1 << 24,
    UBUNTU = 1 << 25;

    static XdgSessionDesktop from_single_string (string s) {
      XdgSessionDesktop result;

      switch (s.down ()) {
      case "gnome": result = XdgSessionDesktop.GNOME; break;
      case "gnome-xorg": result = XdgSessionDesktop.GNOME; break;
      case "gnome-classic": result = XdgSessionDesktop.GNOME; break;
      case "gnome-flashback": result = XdgSessionDesktop.GNOME; break;
      case "ubuntu": result = XdgSessionDesktop.UBUNTU; break;
      case "ubuntu-xorg": result = XdgSessionDesktop.UBUNTU; break;
      case "kde": result = XdgSessionDesktop.KDE; break;
      case "lxde": result = XdgSessionDesktop.LXDE; break;
      case "lxqt": result = XdgSessionDesktop.LXDE; break;
      case "mate": result = XdgSessionDesktop.MATE; break;
      case "razor": result = XdgSessionDesktop.RAZOR; break;
      case "rox": result = XdgSessionDesktop.ROX; break;
      case "tde": result = XdgSessionDesktop.TDE; break;
      case "unity": result = XdgSessionDesktop.UNITY; break;
      case "xfce": result = XdgSessionDesktop.XFCE; break;
      case "xubuntu": result = XdgSessionDesktop.XFCE; break;
      case "ede": result = XdgSessionDesktop.EDE; break;
      case "cinnamon": result = XdgSessionDesktop.CINNAMON; break;
      case "x-cinnamon": result = XdgSessionDesktop.CINNAMON; break;
      case "pantheon": result = XdgSessionDesktop.PANTHEON; break;
      case "dde": result = XdgSessionDesktop.DDE; break;
      case "endless": result = XdgSessionDesktop.ENDLESS; break;
      case "old": result = XdgSessionDesktop.OLD; break;
      default: result = XdgSessionDesktop.UNKNOWN; break;
      }

      return result;
    }

    /**
     * @param s a desktop's name, or several with colons between them, as
     *   XDG_CURRENT_DESKTOP has them, such as Budgie:GNOME
     * @return all the desktops among them that are known
     */
    public static XdgSessionDesktop from_string (string s) {
      XdgSessionDesktop result = 0;

      foreach (unowned string e in s.split (":"))
        result |= from_single_string (e);

      return result;
    }
  }

  public enum XdgSessionType {
    UNSPECIFIED,
    TTY,
    X11,
    WAYLAND,
    MIR;

    public static XdgSessionType from_string (string s) {
      XdgSessionType result;

      switch (s.down ()) {
      default:
      case "unspecified": result = XdgSessionType.UNSPECIFIED; break;
      case "tty": result = XdgSessionType.TTY; break;
      case "x11": result = XdgSessionType.X11; break;
      case "wayland": result = XdgSessionType.WAYLAND; break;
      case "mir": result = XdgSessionType.MIR; break;
      }

      return result;
    }
  }

  static XdgSessionClass session_class;
  static XdgSessionDesktop session_desktop;
  static XdgSessionType session_type;

  public static void environment_initialize () {
    session_class = get_xdg_session_class ();
    session_desktop = get_xdg_session_desktop ();
    session_type = get_xdg_session_type ();

    if (environment_is_session_desktop (XdgSessionDesktop.XFCE)) {
      disable_xfce_dock_shadow ();
    }
  }

  private static void disable_xfce_dock_shadow () {
    string? xfconf_path = Environment.find_program_in_path ("xfconf-query");
    if (xfconf_path == null) {
      warning ("xfconf-query not found in PATH. Cannot disable dock shadow.");
      return;
    }

    try {
      Process.spawn_command_line_sync ("xfconf-query -c xfwm4 -p /general/show_dock_shadow -s false");
      message ("Dock shadow disabled via xfconf-query.");
    } catch (SpawnError e) {
      warning ("Failed to run xfconf-query: %s", e.message);
    }
  }

  public static bool environment_is_session_class (XdgSessionClass type) {
    return (type == session_class);
  }

  public static bool environment_is_session_desktop (XdgSessionDesktop type) {
    return (type & session_desktop) > 0;
  }

  public static bool environment_is_session_type (XdgSessionType type) {
    return (type == session_type);
  }

  public static XdgSessionClass environment_session_class () {
    return session_class;
  }

  public static XdgSessionDesktop environment_session_desktop () {
    return session_desktop;
  }

  /**
   * The name of the file with the applications menu of the desktop in use, or
   * without one, of any desktop that is installed. For GMenu.Tree.
   *
   * @return the file's name, which is "applications.menu" if there is none
   */
  public static string environment_applications_menu () {
    // A desktop can go by several names. GNOME comes last, as those based on
    // it have its name too
    string? own = null;
    if (environment_is_session_desktop (XdgSessionDesktop.CINNAMON))
      own = "cinnamon-";
    else if (environment_is_session_desktop (XdgSessionDesktop.MATE))
      own = "mate-";
    else if (environment_is_session_desktop (XdgSessionDesktop.XFCE))
      own = "xfce-";
    else if (environment_is_session_desktop (XdgSessionDesktop.KDE))
      own = "plasma-";
    else if (environment_is_session_desktop (XdgSessionDesktop.LXDE))
      own = "lxde-";
    else if (environment_is_session_desktop (XdgSessionDesktop.GNOME | XdgSessionDesktop.UBUNTU | XdgSessionDesktop.UNITY))
      own = "gnome-";

    // These two are asked for by name, as they may not set XDG_MENU_PREFIX.
    // Others may set one that is more exact, such as gnome-flashback-
    var own_first = environment_is_session_desktop (XdgSessionDesktop.CINNAMON | XdgSessionDesktop.MATE);

    // Where GMenu looks for it, the user's first
    string[] config_dirs = { Environment.get_user_config_dir () };
    foreach (unowned string dir in Environment.get_system_config_dirs ())
      config_dirs += dir;

    return find_applications_menu (own, own_first, Environment.get_variable ("XDG_MENU_PREFIX"), config_dirs);
  }

  public static XdgSessionType environment_session_type () {
    return session_type;
  }

  static XdgSessionClass get_xdg_session_class () {
    unowned string? result;

    result = Environment.get_variable ("XDG_SESSION_CLASS");
    if (result != null)
      return XdgSessionClass.from_string (result);

    warning ("XDG_SESSION_CLASS not set in this environment!");

    return XdgSessionClass.USER;
  }

  static XdgSessionDesktop get_xdg_session_desktop () {
    unowned string? result;
    XdgSessionDesktop desktop;

    result = Environment.get_variable ("XDG_SESSION_DESKTOP");
    if (result != null) {
      desktop = XdgSessionDesktop.from_string (result);
      if (desktop != XdgSessionDesktop.UNKNOWN)
        return desktop;
    }

    result = Environment.get_variable ("XDG_CURRENT_DESKTOP");
    if (result != null) {
      desktop = XdgSessionDesktop.from_string (result);
      if (desktop != XdgSessionDesktop.UNKNOWN)
        return desktop;
    }

    result = Environment.get_variable ("DESKTOP_SESSION");
    if (result != null) {
      desktop = XdgSessionDesktop.from_string (result);
      if (desktop != XdgSessionDesktop.UNKNOWN)
        return desktop;
    }

    warning ("Neither of XDG_SESSION_DESKTOP, XDG_CURRENT_DESKTOP or DESKTOP_SESSION is set in this environment!");

    return XdgSessionDesktop.UNKNOWN;
  }

  static XdgSessionType get_xdg_session_type () {
    unowned string? result;

    result = Environment.get_variable ("XDG_SESSION_TYPE");
    if (result != null)
      return XdgSessionType.from_string (result);

    warning ("XDG_SESSION_TYPE not set in this environment!");

    if (Gdk.Screen.get_default () is Gdk.X11.Screen)
      return XdgSessionType.X11;

    error ("XdgSessionType could not be determined!");
  }
}
