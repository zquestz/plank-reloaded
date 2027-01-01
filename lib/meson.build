plank_lib_sources = [
  'DBusManager.vala',
  'DockController.vala',
  'DockPreferences.vala',
  'DockRenderer.vala',
  'DragManager.vala',
  'FolderGridManager.vala',
  'HideManager.vala',
  'PositionManager.vala',
  'PreviewManager.vala',
  'DBus/Client.vala',
  'DBus/Interfaces.vala',
  'Docklets/CustomIcon.vala',
  'Docklets/Docklet.vala',
  'Docklets/DockletItem.vala',
  'Docklets/DockletManager.vala',
  'Drawing/Color.vala',
  'Drawing/DrawingService.vala',
  'Drawing/DockTheme.vala',
  'Drawing/Easing.vala',
  'Drawing/Enums.vala',
  'Drawing/Renderer.vala',
  'Drawing/Surface.vala',
  'Drawing/SurfaceCache.vala',
  'Drawing/Theme.vala',
  'Factories/AbstractMain.vala',
  'Factories/Factory.vala',
  'Factories/ItemFactory.vala',
  'Items/ApplicationDockItem.vala',
  'Items/ApplicationDockItemProvider.vala',
  'Items/DefaultApplicationDockItemProvider.vala',
  'Items/DockContainer.vala',
  'Items/DockItem.vala',
  'Items/DockItemDrawValue.vala',
  'Items/DockItemProvider.vala',
  'Items/DockItemPreferences.vala',
  'Items/DockElement.vala',
  'Items/Enums.vala',
  'Items/FileDockItem.vala',
  'Items/PlaceholderDockItem.vala',
  'Items/PlankDockItem.vala',
  'Items/TransientDockItem.vala',
  'Services/Environment.vala',
  'Services/EnvironmentSettings.vala',
  'Services/Logger.vala',
  'Services/Helpers.vala',
  'Services/Paths.vala',
  'Services/Preferences.vala',
  'Services/Settings.vala',
  'Services/System.vala',
  'Services/Unity.vala',
  'Services/Utils.vala',
  'Services/Worker.vala',
  'Widgets/CompositedWindow.vala',
  'Widgets/DockWindow.vala',
  'Widgets/FolderGridWindow.vala',
  'Widgets/HoverWindow.vala',
  'Widgets/PoofWindow.vala',
  'Widgets/PreferencesWindow.vala',
  'Widgets/PreviewWindow.vala',
  'Widgets/TitledSeparatorMenuItem.vala',
]

plank_internal_lib_sources = [
  'InternalAppImage.vala',
  'InternalConsts.vala',
  'InternalDBus.vala',
  'InternalGeometry.vala',
  'InternalMenu.vala',
  'InternalPressure.vala',
  'InternalQuarks.vala',
  'Services/Matcher.vala',
  'Services/WindowControl.vala',
  'Widgets/DockletViewModel.vala',
]

plank_version_sources = configure_file(
  input: 'Version.vala.in',
  output: 'Version.vala',
  configuration: customconf,
)

plank_resources = gnome.compile_resources(
  'plank-resources',
  join_paths(meson.project_source_root(), 'data', 'plank.gresource.xml'),
  source_dir: join_paths(meson.project_source_root(), 'data'),
  c_name: 'plank',
)

plank_internal_lib = static_library(
  'plank-internal',
  plank_internal_lib_sources,
  dependencies: [plank_base_dep, wnck_x11_dep, posix_dep],
  install: false,
  c_args: '-fvisibility=internal',
  vala_args: [
    '--pkg', 'compat',
  ],
)

plank_internal_dep = declare_dependency(
  link_with: [plank_internal_lib],
  include_directories: include_directories('.'),
)

symbols_file = custom_target(
  'plank-symbols',
  output: 'libplank.symbols',
  command: [
    'sh',
    '-c', '''echo "LIBPLANK_1.0 {
  global:
    plank_*;
  local:
    *;
};" > @OUTPUT@''',
  ],
)

plank_lib_kwargs = {
  'dependencies': [
    plank_internal_dep,
    plank_base_dep,
    gmodule_dep,
    wnck_x11_dep,
    posix_dep,
    m_dep,
    xinput_dep,
    xfixes_dep,
  ],
  'include_directories': config_inc_dir,
  'install': true,
  'link_args': ['-Wl,--version-script=' + meson.current_build_dir() / 'libplank.symbols'],
  'link_depends': [symbols_file],
  'install_mode': ['rw-r--r--', 'root', 'root'],
  'soversion': lib_soversion,
  'version': lib_version,
  'vala_vapi': 'plank.vapi',
  'vala_header': 'plank.h',
  'vala_args': [
    '--gresources='
    + join_paths(meson.project_source_root(), 'data', 'plank.gresource.xml'),
    '--pkg', 'config',
    '--pkg', 'compat',
  ],
}

plank_header_install_dir = join_paths(get_option('includedir'), 'plank')

# meson 1.11 replaced the three-value install_dir (library, header, vapi)
# with install_vala_*. Each call stays inside its branch because meson only
# checks features against the guarded version within the if block.
if meson.version().version_compare('>= 1.11.0')
  plank_lib = shared_library(
    'plank',
    plank_lib_sources,
    plank_resources,
    plank_version_sources,
    # meson 1.11.x only honors a directory given to install_vala_header when
    # install_dir is also set, and otherwise silently skips the header
    install_dir: get_option('libdir'),
    install_vala_header: plank_header_install_dir,
    install_vala_vapi: true,
    kwargs: plank_lib_kwargs,
  )
else
  plank_lib = shared_library(
    'plank',
    plank_lib_sources,
    plank_resources,
    plank_version_sources,
    install_dir: [true, plank_header_install_dir, true],
    kwargs: plank_lib_kwargs,
  )
endif

install_data('plank.deps', install_dir: join_paths(get_option('datadir'), 'vala', 'vapi'))

# The public API references Wnck.Screen, so consumers need libwnck
plank_dep = declare_dependency(
  link_with: [plank_lib],
  include_directories: include_directories('.'),
  dependencies: [wnck_dep],
)

configure_file(
  input: 'plank.pc.in',
  output: 'plank.pc',
  configuration: pkgconf,
  install_dir: join_paths(get_option('libdir'), 'pkgconfig'),
)

# The public ABI is a contract with prebuilt third-party docklets, so any
# change to the structs, enums, callbacks, function prototypes or variables
# in plank.h fails abi-check against the committed baseline. After an
# intended change, regenerate the baseline with abi-update.
sh = find_program('sh')
abicheck = files('abicheck.sh')
abicheck_args = [
  meson.current_build_dir() / 'plank.h',
  meson.current_source_dir() / 'plank.abi',
  vala.version(),
]

test(
  'abi-check',
  sh,
  args: [abicheck] + abicheck_args,
  depends: plank_lib,
)

run_target(
  'abi-update',
  command: [sh, abicheck, '--update'] + abicheck_args,
  depends: plank_lib,
)
