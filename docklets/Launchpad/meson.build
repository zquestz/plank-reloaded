docklet_launchpad_sources = [
  'LaunchpadDockItem.vala',
  'LaunchpadDocklet.vala',
  'LaunchpadPreferences.vala',
  'LaunchpadService.vala',
  'LaunchpadWindow.vala',
]

shared_module(
  'docklet-launchpad',
  docklet_launchpad_sources,
  dependencies: [plank_dep, plank_base_dep, wnck_dep, gnomemenu_dep],
  install: true,
  install_dir: docklets_dir,
)
