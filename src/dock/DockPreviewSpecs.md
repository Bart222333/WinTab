# Dock hover preview

Resting the pointer on a running app's Dock icon opens a panel with that app's on-screen window
thumbnails above the icon — the Windows taskbar preview behaviour.

## Trigger and delay

- The pointer must rest on a Dock icon for `hoverDelayInMs` (400 ms, `DockHoverPreview`). Moving to
  another icon restarts the delay; leaving the Dock band hides any open preview at once.
- The open panel acts as a keep-alive zone (`keepRect`): moving the pointer from the icon onto the
  panel keeps the preview, mirroring Windows, where the preview stays while the pointer travels from
  the taskbar button onto it. Clicking a Dock icon opens its preview immediately (skipping the hover
delay) without pinning it, so moving the pointer off the icon and panel dismisses the preview
automatically; clicking the same icon again while visible, or clicking anywhere else, also
dismisses it.

## Gating (all must hold to show)

- `dockPreviewEnabled` preference (default on; General tab toggle, key `dockPreviewEnabled`).
- Screen-recording permission granted — checked inside `DockWindowCaptures`; without it the capture
  returns nothing and no panel shows.
- The switcher is closed (`SwitcherSession.isActive` false), the screen is not locked
  (`ScreenLockEvents`), and Mission Control is inactive (`MissionControl.state() == .inactive`).
- The hovered Dock icon belongs to a running app with at least one on-screen, layer-0 window.

## Geometry source

`DockGeometry` reads the Dock process's accessibility tree: the Dock's AX children hold one AXList
whose children are the icons (subrole `AXApplicationDockItem`, the same tree
`Applications.refreshBadgesAsync` reads for Dock badges). Only icons whose app is running are kept.

Positions arrive in AX space (primary display top-left origin, y growing downward) and are converted
to screen coordinates with the primary display's frame (`NSScreen.screens.first`, the repo's
`Screens.preferred` convention). The cache is refreshed off-main through `AXCallScheduler` and
invalidated when apps launch or quit (`NSWorkspace` notifications), which is when the Dock reflows.
While the pointer is inside the Dock band the cache must be younger than 1 s; anywhere else the hard
staleness budget is 5 s, so a moved or auto-hidden Dock recovers on the next pointer samples.

## Capture

`DockWindowCaptures` lists the app's windows with `CGWindow.windows(.optionOnScreenOnly)` (the
existing wrapper around `CGWindowListCopyWindowInfo`), keeps layer-0 windows with non-zero alpha and
a real size, and screenshots each with `CGWindowListCreateImage(.boundsIgnoreFraming)` off-main
inside one `ActiveWindowCaptures.run` slot, so a quit drains them like the switcher's captures.
Images larger than 640 px on their longest side are downscaled. Minimized and hidden-app windows are
excluded by the on-screen-only filter (this feature does not offer the switcher's minimized-window
handling).

## Presentation

`DockPreviewPanel` is a borderless, non-activating `NSPanel` at `.popUpMenu` level with
the switcher's frosted glass (`FrostedGlassEffectView`). `DockPreviewLayout` places a horizontal row
of aspect-correct thumbnails centred on the icon, on the screen-facing side of the Dock strip (above
a bottom Dock, below a top Dock, right of a left Dock, …), clamped inside the screen; a row too wide
for the screen shrinks proportionally instead of dropping windows. The panel joins all spaces and
rides over full-screen apps (`.fullScreenAuxiliary`). Thumbnails are clickable: clicking one focuses
that window (owning app activates, exact window raises and keys); the kernel's `keepRect` grace keeps
the panel alive while the pointer rests on it, so the pointer can travel from the Dock icon to a
thumbnail without the preview vanishing. Clicking a Dock icon opens its preview immediately without
pinning it, so moving the pointer off the icon and panel dismisses it automatically.

Windows-parity details on each thumbnail:

- **Header**: the app icon plus the window title (falling back to the app name) above every thumbnail,
  so same-app windows stay distinguishable (`DockPreviewLayout.headerHeight`).
- **Selection indicator**: `CGWindowListCopyWindowInfo` lists windows front-to-back, so the first
  match per pid is the app's focused window; its thumbnail gets the theme's pale front-panel green
  outline (the bottom indicator bar was removed on request, and the outline no longer uses amber).
- **Breathing room**: `contentPadding` keeps a margin around the row inside the glass panel.

Clicking a thumbnail is deliberately not part of this feature: the panel ignores mouse events, so the
pointer keeps reaching whatever is behind it.

## Concurrency and staleness

- All AX reads and captures run off-main; cache writes and panel updates run on main.
- `showToken` invalidates a capture whose hover already moved on: every `.scheduleShow`, `.hide` and
  gating hide bumps it, and a capture completion only presents when its token is still current.
- Geometry refreshes are single-flight (`inFlight`) and their completions re-run the pointer handler,
  so a reflowed Dock is re-evaluated with fresh rectangles without polling timers.
