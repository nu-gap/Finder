/*
 * This file is part of FileViewer.
 * Copyright (C) 2026 FileViewer contributors
 *
 * FileViewer is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License version 3,
 * as published by the Free Software Foundation.
 *
 * FileViewer is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with FileViewer. If not, see <https://www.gnu.org/licenses/>.
 *
 * SPDX-License-Identifier: GPL-3.0-only
 */

#import "FVApplication.h"
#import "FVWindow.h"
#import "FVThumbnails.h"
#import "FVDesktop.h"

/* GNUstep filters Command-Option down to Copy and delivers drag updates
   as synthetic events without modifiers. Keep the last physical event's
   flags through the tracking loop, including the final mouse-up. */
@implementation FVFileApplication

- (NSEvent *)nextEventMatchingMask:(NSUInteger)mask untilDate:(NSDate *)limit
                            inMode:(NSString *)mode dequeue:(BOOL)dequeue
{
  NSEvent *event = [super nextEventMatchingMask:mask untilDate:limit inMode:mode dequeue:dequeue];
  if (dequeue && ([event type] == NSLeftMouseDragged || [event type] == NSLeftMouseUp
                  || [event type] == NSFlagsChanged))
    dragModifiers = [event modifierFlags];
  return event;
}

- (NSUInteger)dragModifiers
{
  return dragModifiers;
}

@end

NSDragOperation
FVFileDropOperation (id<NSDraggingInfo> info)
{
  NSDragOperation mask = [info draggingSourceOperationMask];
  if ([NSApp isKindOfClass:[FVFileApplication class]] && [info draggingSource])
    {
      NSUInteger flags = [(FVFileApplication *)NSApp dragModifiers];
      if (flags & NSAlternateKeyMask)
        return mask & ((flags & NSCommandKeyMask) ? NSDragOperationLink : NSDragOperationCopy);
      if (flags & NSCommandKeyMask)
        return mask & NSDragOperationMove;
    }
  if (mask & NSDragOperationMove)
    return NSDragOperationMove;
  if (mask & NSDragOperationCopy)
    return NSDragOperationCopy;
  return mask & NSDragOperationLink;
}

NSString *
FVFileDropKind (NSDragOperation operation)
{
  switch (operation)
    {
      case NSDragOperationMove: return @"move";
      case NSDragOperationCopy: return @"copy";
      case NSDragOperationLink: return @"link";
      default: return nil;
    }
}

static void
FVMenu (NSMenu *root, NSString *title, NSArray *labels, NSArray *actions, NSArray *keys)
{
  id<NSMenuItem> parent = [root addItemWithTitle:title action:NULL keyEquivalent:@""];
  NSMenu *menu = AUTORELEASE ([[NSMenu alloc] initWithTitle:title]);
  NSUInteger i;
  for (i = 0; i < [labels count]; i++)
    [menu addItemWithTitle:[labels objectAtIndex:i]
                    action:NSSelectorFromString ([actions objectAtIndex:i])
             keyEquivalent:[keys objectAtIndex:i]];
  [root setSubmenu:menu forItem:parent];
  if ([title isEqual:@"Window"])
    [NSApp setWindowsMenu:menu];
}

@implementation FVApplication

- (void)applicationWillFinishLaunching:(NSNotification *)note
{
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  [defaults synchronize];
  NSMutableDictionary *domain = [NSMutableDictionary dictionaryWithDictionary:
      [defaults persistentDomainForName:NSGlobalDomain]];
  [domain setObject:@"FileViewer" forKey:@"GSWorkspaceApplication"];
  [defaults setPersistentDomain:domain forName:NSGlobalDomain];
  [defaults synchronize];
}

- (void)applicationWillTerminate:(NSNotification *)note
{
  [servicesTimer invalidate];
  DESTROY (servicesTimer);
  [desktop setEnabled:NO];
  [desktop setShowMountedDrives:NO];
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  [defaults synchronize];
  NSMutableDictionary *domain = [NSMutableDictionary dictionaryWithDictionary:
      [defaults persistentDomainForName:NSGlobalDomain]];
  if ([[domain objectForKey:@"GSWorkspaceApplication"] isEqual:@"FileViewer"])
    {
      [domain removeObjectForKey:@"GSWorkspaceApplication"];
      [defaults setPersistentDomain:domain forName:NSGlobalDomain];
      [defaults synchronize];
    }
}

- (void)applicationDidFinishLaunching:(NSNotification *)note
{
  windows = [[NSMutableArray alloc] init];
  NSString *library = [NSSearchPathForDirectoriesInDomains (NSLibraryDirectory,
      NSUserDomainMask, YES) lastObject];
  ASSIGNCOPY (servicesRegistryPath, [library stringByAppendingPathComponent:
      @"Services/.GNUstepAppList"]);
  ASSIGN (servicesRegistryAttributes, [[NSFileManager defaultManager]
      attributesOfItemAtPath:servicesRegistryPath error:NULL]);
  servicesTimer = RETAIN ([NSTimer scheduledTimerWithTimeInterval:5
      target:self selector:@selector (checkServices:) userInfo:nil repeats:YES]);
  desktop = [[FVDesktop alloc] initWithDirectory:[NSHomeDirectory () stringByAppendingPathComponent:@"Desktop"]];
  [desktop setEnabled:[[NSUserDefaults standardUserDefaults] boolForKey:@"ShowDesktopIcons"]];
  [desktop setShowMountedDrives:[[NSUserDefaults standardUserDefaults] boolForKey:@"ShowMountedDrives"]];
  NSImage *icon = [NSImage imageNamed:@"FileViewer.png"];
  if (icon)
    [NSApp setApplicationIconImage:icon];
  NSMenu *menu = AUTORELEASE ([[NSMenu alloc] initWithTitle:@"FileViewer"]);
  [menu addItemWithTitle:@"About FileViewer"
                  action:@selector (orderFrontStandardAboutPanel:)
           keyEquivalent:@""];
  id<NSMenuItem> preferences = [menu addItemWithTitle:@"Preferences…"
      action:@selector (preferences:) keyEquivalent:@","];
  [preferences setTarget:self];
  FVMenu (menu, @"File",
          [NSArray arrayWithObjects:@"New Window", @"Open", @"Open With…", @"Reset Open With Association",
                                    @"Open Folder in New Window", @"Show Package Contents",
                                    @"New Folder…", @"Rename…", @"Delete Permanently…", @"Get Info", @"Close", nil],
          [NSArray arrayWithObjects:@"newWindow:", @"open:", @"openWith:", @"resetOpenWith:", @"openNewWindow:",
                                    @"packageContents:", @"newFolder:", @"rename:", @"deletePermanently:", @"info:",
                                    @"performClose:", nil],
          [NSArray arrayWithObjects:@"n", @"o", @"", @"", @"", @"", @"", @"", @"", @"i", @"w", nil]);
  FVMenu (
      menu, @"Edit",
      [NSArray arrayWithObjects:@"Undo Last Safe Operation", @"Cut", @"Copy", @"Paste",
                                @"Select All", @"Copy Path", @"Duplicate", @"Move To…",
                                @"Move to Trash", @"Delete Permanently…", @"Cancel Work", nil],
      [NSArray arrayWithObjects:@"undo:", @"cut:", @"copy:", @"paste:", @"selectAll:", @"copyPath:",
                                @"duplicate:", @"moveTo:", @"trash:", @"deletePermanently:",
                                @"cancel:", nil],
      [NSArray arrayWithObjects:@"z", @"x", @"c", @"v", @"a", @"", @"d", @"", @"", @"", @".", nil]);
  FVMenu (menu, @"View",
          [NSArray arrayWithObjects:@"List", @"Columns", @"Icons", @"Larger Icons",
                                    @"Smaller Icons", @"Show Hidden Files", @"Folders First",
                                    @"Refresh", @"Recursive Filename Search", nil],
          [NSArray arrayWithObjects:@"listMode:", @"columnMode:", @"iconMode:", @"largerIcons:",
                                    @"smallerIcons:", @"toggleHidden:", @"toggleFolders:",
                                    @"refresh:", @"search:", nil],
          [NSArray arrayWithObjects:@"1", @"2", @"3", @"+", @"-", @"h", @"", @"r", @"f", nil]);
  FVMenu (menu, @"Go",
          [NSArray arrayWithObjects:@"Back", @"Forward", @"Parent Folder", @"Home",
                                    @"Go to Folder…", @"Add Favorite", @"Remove Favorite", nil],
          [NSArray arrayWithObjects:@"back:", @"forward:", @"parent:", @"home:", @"go:",
                                    @"addFavorite:", @"removeFavorite:", nil],
          [NSArray arrayWithObjects:@"[", @"]", @"u", @"", @"g", @"", @"", nil]);
  id<NSMenuItem> desktopItem = [menu addItemWithTitle:@"Desktop" action:NULL keyEquivalent:@""];
  [menu setSubmenu:[desktop arrangementMenu] forItem:desktopItem];
  FVMenu (menu, @"Window", [NSArray arrayWithObject:@"Minimize"],
          [NSArray arrayWithObject:@"performMiniaturize:"], [NSArray arrayWithObject:@"m"]);
  FVMenu (menu, @"Help", [NSArray arrayWithObject:@"FileViewer Help"],
          [NSArray arrayWithObject:@"help:"], [NSArray arrayWithObject:@"?"]);
  [menu addItemWithTitle:@"Quit" action:@selector (terminate:) keyEquivalent:@"q"];
  [NSApp setMainMenu:menu];
  NSString *initial = [[NSUserDefaults standardUserDefaults] stringForKey:@"LastPath"];
  launched = YES;
  if ([pendingPaths count])
    {
      NSUInteger i;
      for (i = 0; i < [pendingPaths count]; i++)
        [self openPath:[pendingPaths objectAtIndex:i]];
    }
  else
    [self openPath:initial ? initial : NSHomeDirectory ()];
}

- (void)openPath:(NSString *)value
{
  FVWindow *controller = [[FVWindow alloc] initWithPath:value];
  [windows addObject:controller];
  [controller showWindow:self];
  RELEASE (controller);
}

- (void)showDesktopLocationForPath:(NSString *)value
{
  BOOL directory = NO;
  FVWindow *controller = nil;
  NSEnumerator *enumerator;
  FVWindow *candidate;
  NSString *location;
  if (![[NSFileManager defaultManager] fileExistsAtPath:value isDirectory:&directory])
    return;
  location = directory && ![[NSWorkspace sharedWorkspace] isFilePackageAtPath:value]
      ? value : [value stringByDeletingLastPathComponent];
  enumerator = [windows reverseObjectEnumerator];
  while ((candidate = [enumerator nextObject]))
    {
      if (!controller)
        controller = candidate;
      if ([candidate window] == [NSApp mainWindow])
        {
          controller = candidate;
          break;
        }
    }
  if (controller)
    {
      [controller navigate:location];
      if ([[controller window] isMiniaturized])
        [[controller window] deminiaturize:self];
      [controller showWindow:self];
    }
  else
    {
      if (!windows)
        windows = [[NSMutableArray alloc] init];
  NSString *library = [NSSearchPathForDirectoriesInDomains (NSLibraryDirectory,
      NSUserDomainMask, YES) lastObject];
  ASSIGNCOPY (servicesRegistryPath, [library stringByAppendingPathComponent:
      @"Services/.GNUstepAppList"]);
  ASSIGN (servicesRegistryAttributes, [[NSFileManager defaultManager]
      attributesOfItemAtPath:servicesRegistryPath error:NULL]);
  servicesTimer = RETAIN ([NSTimer scheduledTimerWithTimeInterval:5
      target:self selector:@selector (checkServices:) userInfo:nil repeats:YES]);
      [self openPath:location];
    }
  [NSApp activateIgnoringOtherApps:YES];
}

/* Keep desktop drops in the normal operation UI: progress, conflict decisions,
 * cancellation and errors are handled by the destination window. */
- (BOOL)dropFiles:(NSArray *)paths toDirectory:(NSString *)destination operation:(NSDragOperation)action
{
  FVWindow *controller;
  BOOL directory = NO;
  if (!FVFileDropKind (action) || ![paths isKindOfClass:[NSArray class]] || ![paths count]
      || ![[NSFileManager defaultManager] fileExistsAtPath:destination isDirectory:&directory]
      || !directory)
    return NO;
  controller = [[FVWindow alloc] initWithPath:destination];
  if (!windows)
    windows = [[NSMutableArray alloc] init];
  NSString *library = [NSSearchPathForDirectoriesInDomains (NSLibraryDirectory,
      NSUserDomainMask, YES) lastObject];
  ASSIGNCOPY (servicesRegistryPath, [library stringByAppendingPathComponent:
      @"Services/.GNUstepAppList"]);
  ASSIGN (servicesRegistryAttributes, [[NSFileManager defaultManager]
      attributesOfItemAtPath:servicesRegistryPath error:NULL]);
  servicesTimer = RETAIN ([NSTimer scheduledTimerWithTimeInterval:5
      target:self selector:@selector (checkServices:) userInfo:nil repeats:YES]);
  [windows addObject:controller];
  [controller showWindow:self];
  [controller runOperation:FVFileDropKind (action) paths:paths destination:destination];
  RELEASE (controller);
  return YES;
}

- (BOOL)application:(NSApplication *)app openFile:(NSString *)filename
{
  BOOL directory = NO;
  if (![[NSFileManager defaultManager] fileExistsAtPath:filename isDirectory:&directory]
      || !directory)
    return NO;
  if (launched)
    [self openPath:filename];
  else
    {
      if (!pendingPaths)
        pendingPaths = [[NSMutableArray alloc] init];
      [pendingPaths addObject:filename];
    }
  return YES;
}

/* GNUstep sends workspace requests to the application delegate over DO. */
- (BOOL)openFile:(NSString *)path withApplication:(NSString *)application
    andDeactivate:(BOOL)flag
{
  BOOL directory = NO;
  if (![[NSFileManager defaultManager] fileExistsAtPath:path isDirectory:&directory])
    return NO;
  if (application == nil && directory
      && ![[NSWorkspace sharedWorkspace] isFilePackageAtPath:path])
    {
      BOOL opened = [self application:NSApp openFile:path];
      if (opened && flag)
        [NSApp activateIgnoringOtherApps:YES];
      return opened;
    }
  /* NSWorkspace bypasses delegation inside the configured workspace itself. */
  return [[NSWorkspace sharedWorkspace] openFile:path
      withApplication:application andDeactivate:flag];
}

- (void)viewerClosed:(id)controller
{
  [windows removeObjectIdenticalTo:controller];
}

- (void)newWindow:(id)sender
{
  [self openPath:NSHomeDirectory ()];
}

- (void)help:(id)sender
{
  NSRunAlertPanel (
      @"FileViewer",
      @"Use the path menu to visit ancestors. Filter matches names in the current directory; View "
      @"→ Recursive Filename Search searches beneath it. Columns select folders on a single click "
      @"and open files on double-click. Drag copies files; use Cut/Paste or Move To for explicit "
      @"moves. Cancel Work stops listing or copying. See README.md for safety details.",
      @"OK", nil, nil);
}

/* GNUstep's housekeeping notification synchronously reloads NSWorkspace's
 * registry and clears its file-extension icon cache before we redraw. */
- (void)refreshRegisteredIcons
{
  [NSWorkspace sharedWorkspace];
  [[NSNotificationCenter defaultCenter] postNotificationName:@"GSHousekeeping" object:nil];
  [[NSNotificationCenter defaultCenter] postNotificationName:@"FVRegisteredIconsChanged" object:self];
  [desktop refreshRegisteredIcons];
}

- (BOOL)automaticallyRebuildServices
{
  id value = [[NSUserDefaults standardUserDefaults] objectForKey:@"AutomaticallyRebuildServices"];
  return value == nil || [value boolValue];
}

- (void)checkServices:(id)sender
{
  BOOL completed = NO;
  if (servicesTask && ![servicesTask isRunning])
    {
      completed = [servicesTask terminationStatus] == 0;
      if (!completed)
        NSLog (@"make_services exited with status %d", [servicesTask terminationStatus]);
      DESTROY (servicesTask);
    }
  NSDictionary *attributes = servicesRegistryPath ? [[NSFileManager defaultManager]
      attributesOfItemAtPath:servicesRegistryPath error:NULL] : nil;
  /* Compare individual fields: GNUstep file-attribute dictionaries need not
   * implement the enumeration used by NSDictionary's equality method. */
  BOOL changed = attributes && (!servicesRegistryAttributes
      || ![[attributes objectForKey:NSFileModificationDate]
          isEqual:[servicesRegistryAttributes objectForKey:NSFileModificationDate]]
      || ![[attributes objectForKey:NSFileSize]
          isEqual:[servicesRegistryAttributes objectForKey:NSFileSize]]
      || ![[attributes objectForKey:NSFileSystemFileNumber]
          isEqual:[servicesRegistryAttributes objectForKey:NSFileSystemFileNumber]]);
  if (completed || changed)
    {
      ASSIGN (servicesRegistryAttributes, attributes);
      [self refreshRegisteredIcons];
    }
  if (![self automaticallyRebuildServices] || servicesTask
      || (nextServicesRun && [nextServicesRun timeIntervalSinceNow] > 0))
    return;
  /* Also throttle failed launches, so a missing tool does not retry every poll. */
  ASSIGN (nextServicesRun, [NSDate dateWithTimeIntervalSinceNow:3600]);
  NSString *tool = [NSTask launchPathForTool:@"make_services"];
  if (!tool)
    {
      NSLog (@"Unable to locate make_services");
      return;
    }
  servicesTask = [[NSTask alloc] init];
  [servicesTask setLaunchPath:tool];
  [servicesTask setArguments:[NSArray array]];
  @try
    {
      [servicesTask launch];
    }
  @catch (NSException *exception)
    {
      NSLog (@"Unable to run make_services: %@", [exception reason]);
      DESTROY (servicesTask);
    }
}

- (void)toggleAutomaticServices:(NSButton *)sender
{
  [[NSUserDefaults standardUserDefaults] setBool:[sender state] == NSOnState
      forKey:@"AutomaticallyRebuildServices"];
  DESTROY (nextServicesRun);
  [self checkServices:nil];
}

- (void)preferences:(id)sender
{
  if (!preferencesPanel)
    {
      preferencesPanel = [[NSPanel alloc]
          initWithContentRect:NSMakeRect (0, 0, 430, 500)
                    styleMask:NSTitledWindowMask | NSClosableWindowMask
                      backing:NSBackingStoreBuffered defer:NO];
      [preferencesPanel setTitle:@"Preferences"];
      [preferencesPanel setReleasedWhenClosed:NO];
      operationResultsCheckbox = [[NSButton alloc] initWithFrame:NSMakeRect (20, 446, 390, 28)];
      [operationResultsCheckbox setButtonType:NSSwitchButton];
      [operationResultsCheckbox setTitle:@"Show operation results window"];
      [operationResultsCheckbox setTarget:self];
      [operationResultsCheckbox setAction:@selector (toggleOperationResults:)];
      [[preferencesPanel contentView] addSubview:operationResultsCheckbox];
      hideAppExtensionCheckbox = [[NSButton alloc]
          initWithFrame:NSMakeRect (20, 406, 390, 28)];
      [hideAppExtensionCheckbox setButtonType:NSSwitchButton];
      [hideAppExtensionCheckbox setTitle:@"Hide .app extension"];
      [hideAppExtensionCheckbox setTarget:self];
      [hideAppExtensionCheckbox setAction:@selector (toggleAppExtension:)];
      [[preferencesPanel contentView] addSubview:hideAppExtensionCheckbox];
      servicesCheckbox = [[NSButton alloc] initWithFrame:NSMakeRect (20, 366, 390, 28)];
      [servicesCheckbox setButtonType:NSSwitchButton];
      [servicesCheckbox setTitle:@"Update application registry automatically"];
      [servicesCheckbox setToolTip:@"Run make_services at startup and hourly while FileViewer is open."];
      [servicesCheckbox setTarget:self];
      [servicesCheckbox setAction:@selector (toggleAutomaticServices:)];
      [[preferencesPanel contentView] addSubview:servicesCheckbox];
      desktopCheckbox = [[NSButton alloc] initWithFrame:NSMakeRect (20, 326, 390, 28)];
      [desktopCheckbox setButtonType:NSSwitchButton];
      [desktopCheckbox setTitle:@"Show Desktop icons"];
      [desktopCheckbox setTarget:self];
      [desktopCheckbox setAction:@selector (toggleDesktopIcons:)];
      [[preferencesPanel contentView] addSubview:desktopCheckbox];
      mountedDrivesCheckbox = [[NSButton alloc] initWithFrame:NSMakeRect (20, 286, 390, 28)];
      [mountedDrivesCheckbox setButtonType:NSSwitchButton];
      [mountedDrivesCheckbox setTitle:@"Show mounted drives on Desktop"];
      [mountedDrivesCheckbox setTarget:self];
      [mountedDrivesCheckbox setAction:@selector (toggleMountedDrives:)];
      [[preferencesPanel contentView] addSubview:mountedDrivesCheckbox];
      thumbnailCheckbox = [[NSButton alloc] initWithFrame:NSMakeRect (20, 246, 390, 28)];
      [thumbnailCheckbox setButtonType:NSSwitchButton];
      [thumbnailCheckbox setTitle:@"Show thumbnails"];
      [thumbnailCheckbox setTarget:self];
      [thumbnailCheckbox setAction:@selector (toggleThumbnails:)];
      [[preferencesPanel contentView] addSubview:thumbnailCheckbox];
      filenameTooltipCheckbox = [[NSButton alloc] initWithFrame:NSMakeRect (20, 206, 390, 28)];
      [filenameTooltipCheckbox setButtonType:NSSwitchButton];
      [filenameTooltipCheckbox setTitle:@"Show full filenames on hover"];
      [filenameTooltipCheckbox setTarget:self];
      [filenameTooltipCheckbox setAction:@selector (toggleFilenameTooltips:)];
      [[preferencesPanel contentView] addSubview:filenameTooltipCheckbox];
      excludeRunCheckbox = [[NSButton alloc] initWithFrame:NSMakeRect (20, 166, 390, 28)];
      [excludeRunCheckbox setButtonType:NSSwitchButton];
      [excludeRunCheckbox setTitle:@"Exclude filesystems mounted under /run"];
      [excludeRunCheckbox setTarget:self];
      [excludeRunCheckbox setAction:@selector (toggleRunFilesystems:)];
      [[preferencesPanel contentView] addSubview:excludeRunCheckbox];
      hiddenFilesCheckbox = [[NSButton alloc] initWithFrame:NSMakeRect (20, 126, 390, 28)];
      [hiddenFilesCheckbox setButtonType:NSSwitchButton];
      [hiddenFilesCheckbox setTitle:@"Show hidden files and directories"];
      [hiddenFilesCheckbox setTarget:self];
      [hiddenFilesCheckbox setAction:@selector (toggleHiddenFiles:)];
      [[preferencesPanel contentView] addSubview:hiddenFilesCheckbox];
      [[NSNotificationCenter defaultCenter] addObserver:self
          selector:@selector (hiddenFilesPreferencesChanged:) name:@"FVHiddenFilesChanged" object:nil];
      NSTextField *colorLabel = AUTORELEASE ([[NSTextField alloc]
          initWithFrame:NSMakeRect (24, 78, 260, 24)]);
      [colorLabel setStringValue:@"File viewer background:"];
      [colorLabel setEditable:NO];
      [colorLabel setSelectable:NO];
      [colorLabel setBordered:NO];
      [colorLabel setBezeled:NO];
      [colorLabel setDrawsBackground:NO];
      [[preferencesPanel contentView] addSubview:colorLabel];
      backgroundColorWell = [[NSColorWell alloc] initWithFrame:NSMakeRect (310, 74, 90, 30)];
      [backgroundColorWell setTarget:self];
      [backgroundColorWell setAction:@selector (changeBackgroundColor:)];
      [[preferencesPanel contentView] addSubview:backgroundColorWell];
      NSTextField *label = AUTORELEASE ([[NSTextField alloc]
          initWithFrame:NSMakeRect (24, 20, 380, 45)]);
      [label setStringValue:@"Changes apply to all open windows."];
      [label setEditable:NO];
      [label setSelectable:NO];
      [label setBordered:NO];
      [label setBezeled:NO];
      [label setDrawsBackground:NO];
      [[preferencesPanel contentView] addSubview:label];
      [preferencesPanel center];
    }
  [desktopCheckbox setState:[[NSUserDefaults standardUserDefaults] boolForKey:@"ShowDesktopIcons"]
      ? NSOnState : NSOffState];
  [mountedDrivesCheckbox setState:[[NSUserDefaults standardUserDefaults] boolForKey:@"ShowMountedDrives"]
      ? NSOnState : NSOffState];
  [operationResultsCheckbox setState:[[NSUserDefaults standardUserDefaults]
      boolForKey:@"ShowOperationResults"] ? NSOnState : NSOffState];
  [servicesCheckbox setState:[self automaticallyRebuildServices] ? NSOnState : NSOffState];
  [thumbnailCheckbox setState:[FVThumbnailOperation enabled] ? NSOnState : NSOffState];
  [filenameTooltipCheckbox setState:FVFilenameTooltipsEnabled () ? NSOnState : NSOffState];
  [excludeRunCheckbox setState:FVExcludeRunFilesystems () ? NSOnState : NSOffState];
  [hideAppExtensionCheckbox setState:FVHideAppExtension ()
      ? NSOnState : NSOffState];
  [backgroundColorWell setColor:FVViewerBackgroundColor ()];
  [self hiddenFilesPreferencesChanged:nil];
  [preferencesPanel makeKeyAndOrderFront:self];
}

- (void)changeBackgroundColor:(NSColorWell *)sender
{
  NSColor *color = [[sender color] colorUsingColorSpaceName:NSCalibratedRGBColorSpace];
  if (!color)
    return;
  [[NSUserDefaults standardUserDefaults] setObject:[NSArray arrayWithObjects:
      [NSNumber numberWithDouble:[color redComponent]],
      [NSNumber numberWithDouble:[color greenComponent]],
      [NSNumber numberWithDouble:[color blueComponent]], nil] forKey:@"ViewerBackgroundColor"];
  [sender setColor:FVViewerBackgroundColor ()];
  [[NSNotificationCenter defaultCenter] postNotificationName:@"FVAppearancePreferencesChanged"
                                                    object:self];
}

- (void)toggleDesktopIcons:(NSButton *)sender
{
  BOOL show = [sender state] == NSOnState;
  [[NSUserDefaults standardUserDefaults] setBool:show forKey:@"ShowDesktopIcons"];
  [desktop setEnabled:show];
}

- (void)toggleMountedDrives:(NSButton *)sender
{
  BOOL show = [sender state] == NSOnState;
  [[NSUserDefaults standardUserDefaults] setBool:show forKey:@"ShowMountedDrives"];
  [desktop setShowMountedDrives:show];
}

- (void)toggleThumbnails:(id)sender
{
  [[NSUserDefaults standardUserDefaults] setBool:[sender state] == NSOnState
                                         forKey:@"ShowThumbnails"];
  [[NSNotificationCenter defaultCenter] postNotificationName:@"FVThumbnailPreferencesChanged"
                                                    object:self];
}

- (void)toggleAppExtension:(id)sender
{
  [[NSUserDefaults standardUserDefaults] setBool:[sender state] == NSOnState
                                         forKey:@"HideAppExtension"];
  [[NSNotificationCenter defaultCenter]
      postNotificationName:@"FVDisplayNamesChanged" object:self];
}

- (void)toggleFilenameTooltips:(id)sender
{
  [[NSUserDefaults standardUserDefaults] setBool:[sender state] == NSOnState
                                         forKey:@"ShowFilenameTooltips"];
  [[NSNotificationCenter defaultCenter] postNotificationName:@"FVFilenameTooltipsChanged"
                                                    object:self];
}

- (void)toggleRunFilesystems:(id)sender
{
  [[NSUserDefaults standardUserDefaults] setBool:[sender state] == NSOnState
                                         forKey:@"ExcludeRunFilesystems"];
  [[NSNotificationCenter defaultCenter] postNotificationName:@"FVLocationPreferencesChanged"
                                                    object:self];
}

- (void)toggleOperationResults:(id)sender
{
  [[NSUserDefaults standardUserDefaults] setBool:[sender state] == NSOnState
                                         forKey:@"ShowOperationResults"];
}

- (void)toggleHiddenFiles:(id)sender
{
  [[NSUserDefaults standardUserDefaults] setBool:[sender state] == NSOnState forKey:@"Hidden"];
  [[NSNotificationCenter defaultCenter] postNotificationName:@"FVHiddenFilesChanged" object:self];
}

- (void)hiddenFilesPreferencesChanged:(NSNotification *)notification
{
  [hiddenFilesCheckbox setState:[[NSUserDefaults standardUserDefaults] boolForKey:@"Hidden"]
      ? NSOnState : NSOffState];
}

- (void)dealloc
{
  [[NSNotificationCenter defaultCenter] removeObserver:self];
  [servicesTimer invalidate];
  DESTROY (servicesTimer);
  [desktop setEnabled:NO];
  [desktop setShowMountedDrives:NO];
  RELEASE (servicesTask);
  RELEASE (nextServicesRun);
  RELEASE (servicesRegistryPath);
  RELEASE (servicesRegistryAttributes);
  RELEASE (operationResultsCheckbox);
  RELEASE (servicesCheckbox);
  RELEASE (desktop);
  RELEASE (desktopCheckbox);
  RELEASE (mountedDrivesCheckbox);
  RELEASE (backgroundColorWell);
  RELEASE (hiddenFilesCheckbox);
  RELEASE (excludeRunCheckbox);
  RELEASE (thumbnailCheckbox);
  RELEASE (filenameTooltipCheckbox);
  RELEASE (hideAppExtensionCheckbox);
  RELEASE (preferencesPanel);
  RELEASE (windows);
  RELEASE (pendingPaths);
  DEALLOC;
}

@end
