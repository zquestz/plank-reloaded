docklet_launchpad_sources = [
  'LaunchpadBackground.vala',
  'LaunchpadButton.vala',
  'LaunchpadCard.vala',
  'LaunchpadDockItem.vala',
  'LaunchpadDocklet.vala',
  'LaunchpadFavorites.vala',
  'LaunchpadPreferences.vala',
  'LaunchpadPreloader.vala',
  'LaunchpadRecents.vala',
  'LaunchpadService.vala',
  'LaunchpadTile.vala',
  'LaunchpadWindow.vala',
]

shared_module(
  'docklet-launchpad',
  docklet_launchpad_sources,
  dependencies: [plank_dep, plank_base_dep, wnck_dep, gnomemenu_dep],
  install: true,
  install_dir: docklets_dir,
)
