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

#import <AppKit/AppKit.h>

@class FVDesktop;

@interface FVFileApplication : NSApplication
{
  NSUInteger dragModifiers;
}
- (NSUInteger)dragModifiers;
@end

enum { FVFileDragMask = NSDragOperationMove | NSDragOperationCopy | NSDragOperationLink };
NSDragOperation FVFileDropOperation (id<NSDraggingInfo> info);
NSString *FVFileDropKind (NSDragOperation operation);

@interface FVApplication : NSObject
{
  NSMutableArray *windows;
  NSMutableArray *pendingPaths;
  BOOL launched;
  NSPanel *preferencesPanel;
  FVDesktop *desktop;
  NSButton *desktopCheckbox;
  NSButton *mountedDrivesCheckbox;
  NSButton *thumbnailCheckbox;
  NSButton *filenameTooltipCheckbox;
  NSButton *hideAppExtensionCheckbox;
  NSButton *excludeRunCheckbox;
  NSButton *hiddenFilesCheckbox;
  NSColorWell *backgroundColorWell;
  NSButton *servicesCheckbox;
  NSButton *operationResultsCheckbox;
  NSTimer *servicesTimer;
  NSTask *servicesTask;
  NSDate *nextServicesRun;
  NSString *servicesRegistryPath;
  NSDictionary *servicesRegistryAttributes;
}

- (BOOL)openFile:(NSString *)path withApplication:(NSString *)application
    andDeactivate:(BOOL)flag;
- (void)newWindow:(id)sender;
- (void)openPath:(NSString *)path;
- (void)showDesktopLocationForPath:(NSString *)path;
- (BOOL)dropFiles:(NSArray *)paths toDirectory:(NSString *)destination operation:(NSDragOperation)action;
- (void)preferences:(id)sender;

@end
