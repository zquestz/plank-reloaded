docklet_launchpad_sources = [
  'LaunchpadDockItem.vala',
  'LaunchpadDocklet.vala',
  'LaunchpadPreferences.vala',
  'LaunchpadService.vala',
  'LaunchpadWindow.vala',
]

docklet_launchpad_resources = gnome.compile_resources(
  'docky-launchpad-resources',
  'launchpad.gresource.xml',
  c_name: 'docky_launchpad',
)

shared_module(
  'docklet-launchpad',
  docklet_launchpad_sources,
  docklet_launchpad_resources,
  dependencies: [plank_dep, plank_base_dep, wnck_dep, gnomemenu_dep],
  install: true,
  install_dir: docklets_dir,
)
