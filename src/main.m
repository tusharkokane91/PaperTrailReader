#import <AppKit/AppKit.h>
#import <WebKit/WebKit.h>
#import "MarkdownRenderer.h"

static NSString * const PTThemeDefaultsKey = @"PTThemeMode";

@interface PTFileNode : NSObject
@property (nonatomic, strong) NSURL *url;
@property (nonatomic, copy) NSString *name;
@property (nonatomic, assign) BOOL isDirectory;
@property (nonatomic, strong) NSArray<PTFileNode *> *children;
@end

@implementation PTFileNode
@end

@interface PTSidebarViewController : NSViewController <NSOutlineViewDataSource, NSOutlineViewDelegate, NSSearchFieldDelegate>
@property (nonatomic, strong, readonly) NSURL *rootURL;
@property (nonatomic, copy, nullable) void (^onSelectFile)(NSURL *url);
- (instancetype)initWithRootURL:(NSURL *)rootURL;
- (void)setRoot:(NSURL *)url;
- (void)highlightURL:(NSURL *)url;
- (void)focusFilter;
@end

@interface PTWebViewController : NSViewController <WKNavigationDelegate, NSSearchFieldDelegate>
@property (nonatomic, copy, nullable) void (^onOpenMarkdown)(NSURL *url, NSString * _Nullable fragment);
- (void)loadMarkdownURL:(NSURL *)url fragment:(NSString * _Nullable)fragment recordHistory:(BOOL)record;
- (void)reloadPreservingScroll:(BOOL)preserve;
- (nullable NSURL *)goBack;
- (nullable NSURL *)goForward;
- (void)adjustZoom:(NSInteger)delta;
- (void)resetZoom;
- (void)focusFind;
- (void)applyTheme:(PTThemeMode)mode;
@end

@interface PTReaderSplitViewController : NSSplitViewController
- (instancetype)initWithRootURL:(NSURL *)rootURL;
- (void)openURL:(NSURL *)url;
- (void)promptOpen;
- (void)toggleSidebar;
- (void)reloadCurrent;
- (void)focusFind;
- (void)focusSidebarFilter;
- (void)goBack;
- (void)goForward;
- (void)adjustZoom:(NSInteger)delta;
- (void)resetZoom;
- (void)applyTheme:(PTThemeMode)mode;
@end

@interface PTAppDelegate : NSObject <NSApplicationDelegate>
@end

// MARK: - Sidebar

@implementation PTSidebarViewController {
    NSURL *_rootURL;
    NSArray<PTFileNode *> *_allNodes;
    NSArray<PTFileNode *> *_visibleNodes;
    NSSearchField *_searchField;
    NSOutlineView *_outlineView;
    BOOL _suppressSelection;
}

- (instancetype)initWithRootURL:(NSURL *)rootURL {
    if ((self = [super initWithNibName:nil bundle:nil])) {
        _rootURL = rootURL;
    }
    return self;
}

- (void)loadView {
    NSVisualEffectView *container = [[NSVisualEffectView alloc] init];
    container.material = NSVisualEffectMaterialSidebar;
    container.blendingMode = NSVisualEffectBlendingModeBehindWindow;

    _searchField = [[NSSearchField alloc] init];
    _searchField.placeholderString = @"Filter files (Cmd+L)";
    _searchField.delegate = self;
    _searchField.translatesAutoresizingMaskIntoConstraints = NO;

    NSTableColumn *col = [[NSTableColumn alloc] initWithIdentifier:@"Name"];
    _outlineView = [[NSOutlineView alloc] init];
    [_outlineView addTableColumn:col];
    _outlineView.outlineTableColumn = col;
    _outlineView.headerView = nil;
    _outlineView.dataSource = self;
    _outlineView.delegate = self;
    _outlineView.rowHeight = 24.0;
    _outlineView.style = NSTableViewStyleSourceList;

    NSScrollView *scroll = [[NSScrollView alloc] init];
    scroll.documentView = _outlineView;
    scroll.hasVerticalScroller = YES;
    scroll.drawsBackground = NO;
    scroll.translatesAutoresizingMaskIntoConstraints = NO;

    [container addSubview:_searchField];
    [container addSubview:scroll];
    [NSLayoutConstraint activateConstraints:@[
        [_searchField.topAnchor constraintEqualToAnchor:container.safeAreaLayoutGuide.topAnchor constant:10],
        [_searchField.leadingAnchor constraintEqualToAnchor:container.leadingAnchor constant:10],
        [_searchField.trailingAnchor constraintEqualToAnchor:container.trailingAnchor constant:-10],
        [scroll.topAnchor constraintEqualToAnchor:_searchField.bottomAnchor constant:8],
        [scroll.leadingAnchor constraintEqualToAnchor:container.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:container.trailingAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:container.bottomAnchor]
    ]];

    self.view = container;
    [self reloadTree];
}

- (void)setRoot:(NSURL *)url {
    _rootURL = url;
    [self reloadTree];
}

- (void)focusFilter {
    [self.view.window makeFirstResponder:_searchField];
}

- (void)highlightURL:(NSURL *)url {
    NSString *target = url.URLByStandardizingPath.path;
    _suppressSelection = YES;
    [self findAndSelectInNodes:_visibleNodes targetPath:target];
    _suppressSelection = NO;
}

- (BOOL)findAndSelectInNodes:(NSArray<PTFileNode *> *)nodes targetPath:(NSString *)target {
    for (PTFileNode *node in nodes) {
        if (!node.isDirectory && [node.url.URLByStandardizingPath.path isEqualToString:target]) {
            NSInteger row = [_outlineView rowForItem:node];
            if (row >= 0) {
                [_outlineView selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)row] byExtendingSelection:NO];
                [_outlineView scrollRowToVisible:row];
            }
            return YES;
        }
        if (node.isDirectory) {
            [_outlineView expandItem:node];
            if ([self findAndSelectInNodes:node.children targetPath:target]) return YES;
        }
    }
    return NO;
}

- (void)controlTextDidChange:(NSNotification *)obj {
    [self applyFilter];
}

- (void)reloadTree {
    _allNodes = [self buildNodesAtDir:_rootURL];
    [self applyFilter];
}

- (void)applyFilter {
    NSString *q = [[_searchField.stringValue stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] lowercaseString];
    _visibleNodes = q.length == 0 ? _allNodes : [self filterNodes:_allNodes query:q];
    [_outlineView reloadData];
    for (PTFileNode *node in _visibleNodes) {
        if (node.isDirectory) {
            [_outlineView expandItem:node expandChildren:(q.length > 0)];
        }
    }
}

- (NSArray<PTFileNode *> *)filterNodes:(NSArray<PTFileNode *> *)nodes query:(NSString *)q {
    NSMutableArray<PTFileNode *> *out = [NSMutableArray array];
    for (PTFileNode *n in nodes) {
        if (n.isDirectory) {
            NSArray<PTFileNode *> *kids = [self filterNodes:n.children query:q];
            if (kids.count > 0 || [n.name.lowercaseString containsString:q]) {
                PTFileNode *copy = [[PTFileNode alloc] init];
                copy.url = n.url;
                copy.name = n.name;
                copy.isDirectory = YES;
                copy.children = kids.count > 0 ? kids : n.children;
                [out addObject:copy];
            }
        } else if ([n.name.lowercaseString containsString:q]) {
            [out addObject:n];
        }
    }
    return out;
}

- (NSArray<PTFileNode *> *)buildNodesAtDir:(NSURL *)dir {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSArray<NSURL *> *urls = [fm contentsOfDirectoryAtURL:dir
                               includingPropertiesForKeys:@[NSURLIsDirectoryKey]
                                                  options:NSDirectoryEnumerationSkipsHiddenFiles
                                                    error:nil];
    if (!urls) return @[];
    NSMutableArray<PTFileNode *> *dirs = [NSMutableArray array];
    NSMutableArray<PTFileNode *> *files = [NSMutableArray array];

    for (NSURL *u in urls) {
        NSNumber *isDirNum = nil;
        [u getResourceValue:&isDirNum forKey:NSURLIsDirectoryKey error:nil];
        if (isDirNum.boolValue) {
            NSArray<PTFileNode *> *kids = [self buildNodesAtDir:u];
            if (kids.count > 0) {
                PTFileNode *n = [[PTFileNode alloc] init];
                n.url = u; n.name = u.lastPathComponent; n.isDirectory = YES; n.children = kids;
                [dirs addObject:n];
            }
        } else if ([[u.pathExtension lowercaseString] isEqualToString:@"md"] || [[u.pathExtension lowercaseString] isEqualToString:@"markdown"]) {
            PTFileNode *n = [[PTFileNode alloc] init];
            n.url = u; n.name = u.lastPathComponent; n.isDirectory = NO; n.children = @[];
            [files addObject:n];
        }
    }
    [dirs sortUsingComparator:^NSComparisonResult(PTFileNode *a, PTFileNode *b) {
        return [a.name localizedStandardCompare:b.name];
    }];
    [files sortUsingComparator:^NSComparisonResult(PTFileNode *a, PTFileNode *b) {
        return [a.name localizedStandardCompare:b.name];
    }];
    return [dirs arrayByAddingObjectsFromArray:files];
}

- (NSInteger)outlineView:(NSOutlineView *)outlineView numberOfChildrenOfItem:(id)item {
    return item ? ((PTFileNode *)item).children.count : _visibleNodes.count;
}

- (id)outlineView:(NSOutlineView *)outlineView child:(NSInteger)index ofItem:(id)item {
    return item ? ((PTFileNode *)item).children[(NSUInteger)index] : _visibleNodes[(NSUInteger)index];
}

- (BOOL)outlineView:(NSOutlineView *)outlineView isItemExpandable:(id)item {
    return ((PTFileNode *)item).isDirectory;
}

- (NSView *)outlineView:(NSOutlineView *)outlineView viewForTableColumn:(NSTableColumn *)tableColumn item:(id)item {
    PTFileNode *node = (PTFileNode *)item;
    NSTableCellView *cell = [outlineView makeViewWithIdentifier:@"Cell" owner:self];
    if (!cell) {
        cell = [[NSTableCellView alloc] init];
        cell.identifier = @"Cell";
        NSTextField *tf = [NSTextField labelWithString:@""];
        tf.lineBreakMode = NSLineBreakByTruncatingMiddle;
        tf.translatesAutoresizingMaskIntoConstraints = NO;
        [cell addSubview:tf];
        cell.textField = tf;
        [NSLayoutConstraint activateConstraints:@[
            [tf.leadingAnchor constraintEqualToAnchor:cell.leadingAnchor constant:6],
            [tf.trailingAnchor constraintEqualToAnchor:cell.trailingAnchor constant:-6],
            [tf.centerYAnchor constraintEqualToAnchor:cell.centerYAnchor]
        ]];
    }
    cell.textField.stringValue = node.name;
    cell.textField.font = [NSFont systemFontOfSize:12.5 weight:(node.isDirectory ? NSFontWeightSemibold : NSFontWeightRegular)];
    return cell;
}

- (void)outlineViewSelectionDidChange:(NSNotification *)notification {
    if (_suppressSelection) return;
    NSInteger row = _outlineView.selectedRow;
    if (row < 0) return;
    PTFileNode *node = [_outlineView itemAtRow:row];
    if (node && !node.isDirectory && self.onSelectFile) {
        self.onSelectFile(node.url);
    }
}

@end

// MARK: - WebView

@implementation PTWebViewController {
    WKWebView *_webView;
    NSVisualEffectView *_findBar;
    NSSearchField *_findField;
    NSLayoutConstraint *_findTopConstraint;

    NSURL *_currentURL;
    NSString *_pendingFragment;
    NSNumber *_pendingScrollY;
    NSInteger _zoomPercent;
    PTThemeMode _themeMode;
    NSMutableArray<NSURL *> *_history;
    NSInteger _historyIndex;

    dispatch_source_t _watchSource;
    dispatch_block_t _reloadWork;
}

- (instancetype)init {
    if ((self = [super initWithNibName:nil bundle:nil])) {
        _zoomPercent = 100;
        _themeMode = (PTThemeMode)[[NSUserDefaults standardUserDefaults] integerForKey:PTThemeDefaultsKey];
        _history = [NSMutableArray array];
        _historyIndex = -1;
    }
    return self;
}

- (void)dealloc {
    [self stopWatching];
}

- (void)loadView {
    NSView *root = [[NSView alloc] init];
    WKWebViewConfiguration *cfg = [[WKWebViewConfiguration alloc] init];
    [cfg.preferences setValue:@YES forKey:@"developerExtrasEnabled"];
    [cfg.preferences setValue:@YES forKey:@"allowFileAccessFromFileURLs"];
    [cfg.preferences setValue:@YES forKey:@"allowUniversalAccessFromFileURLs"];
    _webView = [[WKWebView alloc] initWithFrame:NSZeroRect configuration:cfg];
    _webView.navigationDelegate = self;
    _webView.translatesAutoresizingMaskIntoConstraints = NO;

    _findBar = [[NSVisualEffectView alloc] init];
    _findBar.material = NSVisualEffectMaterialHeaderView;
    _findBar.blendingMode = NSVisualEffectBlendingModeWithinWindow;
    _findBar.state = NSVisualEffectStateActive;
    _findBar.hidden = YES;
    _findBar.translatesAutoresizingMaskIntoConstraints = NO;

    _findField = [[NSSearchField alloc] init];
    _findField.placeholderString = @"Find in page (Enter = next, Esc = close)";
    _findField.delegate = self;
    _findField.translatesAutoresizingMaskIntoConstraints = NO;

    NSButton *prevBtn = [NSButton buttonWithTitle:@"‹" target:self action:@selector(findPrev)];
    NSButton *nextBtn = [NSButton buttonWithTitle:@"›" target:self action:@selector(findNext)];
    NSButton *closeBtn = [NSButton buttonWithTitle:@"✕" target:self action:@selector(closeFind)];
    for (NSButton *b in @[prevBtn, nextBtn, closeBtn]) {
        b.bezelStyle = NSBezelStyleRounded;
        b.translatesAutoresizingMaskIntoConstraints = NO;
        [_findBar addSubview:b];
    }
    [_findBar addSubview:_findField];

    [root addSubview:_findBar];
    [root addSubview:_webView];
    _findTopConstraint = [_webView.topAnchor constraintEqualToAnchor:root.topAnchor];

    [NSLayoutConstraint activateConstraints:@[
        [_findBar.topAnchor constraintEqualToAnchor:root.topAnchor],
        [_findBar.leadingAnchor constraintEqualToAnchor:root.leadingAnchor],
        [_findBar.trailingAnchor constraintEqualToAnchor:root.trailingAnchor],
        [_findBar.heightAnchor constraintEqualToConstant:38],

        [_findField.leadingAnchor constraintEqualToAnchor:_findBar.leadingAnchor constant:12],
        [_findField.centerYAnchor constraintEqualToAnchor:_findBar.centerYAnchor],
        [_findField.widthAnchor constraintGreaterThanOrEqualToConstant:240],

        [prevBtn.leadingAnchor constraintEqualToAnchor:_findField.trailingAnchor constant:8],
        [prevBtn.centerYAnchor constraintEqualToAnchor:_findBar.centerYAnchor],
        [nextBtn.leadingAnchor constraintEqualToAnchor:prevBtn.trailingAnchor constant:4],
        [nextBtn.centerYAnchor constraintEqualToAnchor:_findBar.centerYAnchor],
        [closeBtn.leadingAnchor constraintEqualToAnchor:nextBtn.trailingAnchor constant:8],
        [closeBtn.trailingAnchor constraintLessThanOrEqualToAnchor:_findBar.trailingAnchor constant:-12],
        [closeBtn.centerYAnchor constraintEqualToAnchor:_findBar.centerYAnchor],

        _findTopConstraint,
        [_webView.leadingAnchor constraintEqualToAnchor:root.leadingAnchor],
        [_webView.trailingAnchor constraintEqualToAnchor:root.trailingAnchor],
        [_webView.bottomAnchor constraintEqualToAnchor:root.bottomAnchor]
    ]];

    self.view = root;
    [self loadWelcome];
}

- (void)loadMarkdownURL:(NSURL *)url fragment:(NSString *)fragment recordHistory:(BOOL)record {
    NSURL *std = url.URLByStandardizingPath;
    if (record && ![_currentURL.URLByStandardizingPath isEqual:std]) {
        if (_historyIndex + 1 < (NSInteger)_history.count) {
            [_history removeObjectsInRange:NSMakeRange((NSUInteger)(_historyIndex + 1), _history.count - (NSUInteger)(_historyIndex + 1))];
        }
        [_history addObject:std];
        _historyIndex = (NSInteger)_history.count - 1;
    }
    _currentURL = std;
    _pendingFragment = fragment;
    _pendingScrollY = nil;
    [self renderCurrentURL];
    [self watchFile:std];
}

- (void)reloadPreservingScroll:(BOOL)preserve {
    if (!_currentURL) return;
    if (preserve) {
        __weak typeof(self) weakSelf = self;
        [_webView evaluateJavaScript:@"window.scrollY" completionHandler:^(id val, NSError *err) {
            dispatch_async(dispatch_get_main_queue(), ^{
                __strong typeof(self) strongSelf = weakSelf;
                if (!strongSelf) return;
                if ([val isKindOfClass:[NSNumber class]]) strongSelf->_pendingScrollY = (NSNumber *)val;
                [strongSelf renderCurrentURL];
            });
        }];
    } else {
        [self renderCurrentURL];
    }
}

- (NSURL *)goBack {
    if (_historyIndex <= 0) return nil;
    _historyIndex -= 1;
    NSURL *url = _history[(NSUInteger)_historyIndex];
    [self loadMarkdownURL:url fragment:nil recordHistory:NO];
    return url;
}

- (NSURL *)goForward {
    if (_historyIndex + 1 >= (NSInteger)_history.count) return nil;
    _historyIndex += 1;
    NSURL *url = _history[(NSUInteger)_historyIndex];
    [self loadMarkdownURL:url fragment:nil recordHistory:NO];
    return url;
}

- (void)adjustZoom:(NSInteger)delta {
    _zoomPercent = MAX(70, MIN(180, _zoomPercent + delta));
    [self reloadPreservingScroll:YES];
}

- (void)resetZoom {
    _zoomPercent = 100;
    [self reloadPreservingScroll:YES];
}

- (void)focusFind {
    _findBar.hidden = NO;
    _findTopConstraint.constant = 38;
    [self.view.window makeFirstResponder:_findField];
}

- (void)closeFind {
    _findBar.hidden = YES;
    _findTopConstraint.constant = 0;
    [self.view.window makeFirstResponder:_webView];
}

- (void)findNext { [self runFindBackwards:NO]; }
- (void)findPrev { [self runFindBackwards:YES]; }

- (BOOL)control:(NSControl *)control textView:(NSTextView *)textView doCommandBySelector:(SEL)commandSelector {
    if (commandSelector == @selector(insertNewline:)) {
        BOOL shift = (NSApp.currentEvent.modifierFlags & NSEventModifierFlagShift) != 0;
        [self runFindBackwards:shift];
        return YES;
    }
    if (commandSelector == @selector(cancelOperation:)) {
        [self closeFind];
        return YES;
    }
    return NO;
}

- (void)runFindBackwards:(BOOL)backwards {
    NSString *q = _findField.stringValue;
    if (q.length == 0) return;
    NSString *esc = [[q stringByReplacingOccurrencesOfString:@"\\" withString:@"\\\\"] stringByReplacingOccurrencesOfString:@"'" withString:@"\\'"];
    NSString *js = [NSString stringWithFormat:@"window.find('%@', false, %@, true, false, true, false)", esc, backwards ? @"true" : @"false"];
    [_webView evaluateJavaScript:js completionHandler:nil];
}

- (void)renderCurrentURL {
    if (!_currentURL) return;
    NSString *text = [NSString stringWithContentsOfURL:_currentURL encoding:NSUTF8StringEncoding error:nil];
    if (!text) return;
    NSString *html = [PTMarkdownRenderer renderDocumentWithMarkdown:text title:_currentURL.lastPathComponent zoomPercent:_zoomPercent theme:_themeMode];
    [_webView loadHTMLString:html baseURL:_currentURL.URLByDeletingLastPathComponent];
}

- (void)loadWelcome {
    NSString *welcome = [PTMarkdownRenderer renderDocumentWithMarkdown:@"# PaperTrail Reader\n\nSelect a file from the sidebar (`Cmd+B`) or press `Cmd+O` to open any Markdown file."
                                                                 title:@"PaperTrail Reader"
                                                           zoomPercent:_zoomPercent
                                                                 theme:_themeMode];
    [_webView loadHTMLString:welcome baseURL:nil];
}

- (void)applyTheme:(PTThemeMode)mode {
    if (_themeMode == mode) return;
    _themeMode = mode;
    if (_currentURL) {
        [self reloadPreservingScroll:YES];
    } else {
        [self loadWelcome];
    }
}

- (void)watchFile:(NSURL *)url {
    [self stopWatching];
    int fd = open(url.path.fileSystemRepresentation, O_EVTONLY);
    if (fd < 0) return;
    dispatch_source_t src = dispatch_source_create(DISPATCH_SOURCE_TYPE_VNODE, (uintptr_t)fd, DISPATCH_VNODE_WRITE | DISPATCH_VNODE_RENAME | DISPATCH_VNODE_DELETE, dispatch_get_main_queue());
    __weak typeof(self) weakSelf = self;
    dispatch_source_set_event_handler(src, ^{
        __strong typeof(self) strongSelf = weakSelf;
        if (!strongSelf) return;
        unsigned long flags = dispatch_source_get_data(src);
        if (strongSelf->_reloadWork) dispatch_block_cancel(strongSelf->_reloadWork);
        dispatch_block_t work = dispatch_block_create(0, ^{
            __strong typeof(self) s = weakSelf;
            if (!s) return;
            [s reloadPreservingScroll:YES];
            if ((flags & (DISPATCH_VNODE_RENAME | DISPATCH_VNODE_DELETE)) != 0) {
                [s watchFile:url];
            }
        });
        strongSelf->_reloadWork = work;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(80 * NSEC_PER_MSEC)), dispatch_get_main_queue(), work);
    });
    dispatch_source_set_cancel_handler(src, ^{
        close(fd);
    });
    dispatch_resume(src);
    _watchSource = src;
}

- (void)stopWatching {
    if (_reloadWork) {
        dispatch_block_cancel(_reloadWork);
        _reloadWork = nil;
    }
    if (_watchSource) {
        dispatch_source_cancel(_watchSource);
        _watchSource = nil;
    }
}

- (void)webView:(WKWebView *)webView didFinishNavigation:(WKNavigation *)navigation {
    if (_pendingFragment.length > 0) {
        NSString *frag = _pendingFragment;
        _pendingFragment = nil;
        NSString *esc = [frag stringByReplacingOccurrencesOfString:@"'" withString:@"\\'"];
        NSString *js = [NSString stringWithFormat:@"document.getElementById('%@')?.scrollIntoView({behavior:'auto', block:'start'});", esc];
        [_webView evaluateJavaScript:js completionHandler:nil];
    } else if (_pendingScrollY != nil) {
        double y = _pendingScrollY.doubleValue;
        _pendingScrollY = nil;
        [_webView evaluateJavaScript:[NSString stringWithFormat:@"window.scrollTo(0, %f);", y] completionHandler:nil];
    }
}

- (void)webView:(WKWebView *)webView decidePolicyForNavigationAction:(WKNavigationAction *)navigationAction decisionHandler:(void (^)(WKNavigationActionPolicy))decisionHandler {
    if (navigationAction.navigationType != WKNavigationTypeLinkActivated || !navigationAction.request.URL) {
        decisionHandler(WKNavigationActionPolicyAllow);
        return;
    }
    NSURL *url = navigationAction.request.URL;
    if ([url.scheme isEqualToString:@"http"] || [url.scheme isEqualToString:@"https"]) {
        [[NSWorkspace sharedWorkspace] openURL:url];
        decisionHandler(WKNavigationActionPolicyCancel);
        return;
    }
    if (url.isFileURL) {
        NSString *frag = url.fragment;
        NSURLComponents *comps = [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO];
        comps.fragment = nil;
        NSURL *target = (comps.URL ?: url).URLByStandardizingPath;
        if ([target isEqual:_currentURL.URLByStandardizingPath] && frag.length > 0) {
            NSString *esc = [frag stringByReplacingOccurrencesOfString:@"'" withString:@"\\'"];
            NSString *js = [NSString stringWithFormat:@"document.getElementById('%@')?.scrollIntoView({behavior:'smooth', block:'start'});", esc];
            [_webView evaluateJavaScript:js completionHandler:nil];
        } else if ([[target.pathExtension lowercaseString] isEqualToString:@"md"] || [[target.pathExtension lowercaseString] isEqualToString:@"markdown"]) {
            if (self.onOpenMarkdown) self.onOpenMarkdown(target, frag);
        } else {
            [[NSWorkspace sharedWorkspace] openURL:target];
        }
        decisionHandler(WKNavigationActionPolicyCancel);
        return;
    }
    decisionHandler(WKNavigationActionPolicyCancel);
}

@end

// MARK: - Split Controller

@implementation PTReaderSplitViewController {
    PTSidebarViewController *_sidebarVC;
    PTWebViewController *_webVC;
    NSSplitViewItem *_sidebarItem;
}

- (instancetype)initWithRootURL:(NSURL *)rootURL {
    if ((self = [super initWithNibName:nil bundle:nil])) {
        _sidebarVC = [[PTSidebarViewController alloc] initWithRootURL:rootURL];
        _webVC = [[PTWebViewController alloc] init];

        __weak typeof(self) weakSelf = self;
        _sidebarVC.onSelectFile = ^(NSURL *url) {
            __strong typeof(self) s = weakSelf;
            if (!s) return;
            [s->_webVC loadMarkdownURL:url fragment:nil recordHistory:YES];
            s.view.window.title = url.lastPathComponent;
        };
        _webVC.onOpenMarkdown = ^(NSURL *url, NSString *frag) {
            __strong typeof(self) s = weakSelf;
            if (!s) return;
            [s->_webVC loadMarkdownURL:url fragment:frag recordHistory:YES];
            [s->_sidebarVC highlightURL:url];
            s.view.window.title = url.lastPathComponent;
        };
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    _sidebarItem = [NSSplitViewItem sidebarWithViewController:_sidebarVC];
    _sidebarItem.minimumThickness = 210;
    _sidebarItem.maximumThickness = 360;
    _sidebarItem.canCollapse = YES;

    NSSplitViewItem *webItem = [NSSplitViewItem splitViewItemWithViewController:_webVC];
    webItem.minimumThickness = 440;

    [self addSplitViewItem:_sidebarItem];
    [self addSplitViewItem:webItem];
}

- (void)openURL:(NSURL *)url {
    NSURL *std = url.URLByStandardizingPath;
    BOOL isDir = NO;
    if (![[NSFileManager defaultManager] fileExistsAtPath:std.path isDirectory:&isDir]) return;
    if (isDir) {
        [_sidebarVC setRoot:std];
    } else {
        NSString *rootPath = _sidebarVC.rootURL.URLByStandardizingPath.path;
        BOOL insideRoot = [std.path isEqualToString:rootPath] ||
                          [std.path hasPrefix:[rootPath stringByAppendingString:@"/"]];
        if (!insideRoot) {
            [_sidebarVC setRoot:std.URLByDeletingLastPathComponent];
        }
        [_sidebarVC highlightURL:std];
        [_webVC loadMarkdownURL:std fragment:nil recordHistory:YES];
        self.view.window.title = std.lastPathComponent;
    }
}

- (void)promptOpen {
    NSOpenPanel *panel = [NSOpenPanel openPanel];
    panel.canChooseFiles = YES;
    panel.canChooseDirectories = YES;
    panel.allowsMultipleSelection = NO;
    panel.directoryURL = _sidebarVC.rootURL;
    if ([panel runModal] == NSModalResponseOK && panel.URL) {
        [self openURL:panel.URL];
    }
}

- (void)toggleSidebar { _sidebarItem.animator.collapsed = !_sidebarItem.isCollapsed; }
- (void)reloadCurrent { [_webVC reloadPreservingScroll:YES]; }
- (void)focusFind { [_webVC focusFind]; }
- (void)focusSidebarFilter {
    if (_sidebarItem.isCollapsed) _sidebarItem.animator.collapsed = NO;
    [_sidebarVC focusFilter];
}
- (void)goBack {
    NSURL *u = [_webVC goBack];
    if (u) { [_sidebarVC highlightURL:u]; self.view.window.title = u.lastPathComponent; }
}
- (void)goForward {
    NSURL *u = [_webVC goForward];
    if (u) { [_sidebarVC highlightURL:u]; self.view.window.title = u.lastPathComponent; }
}
- (void)adjustZoom:(NSInteger)delta { [_webVC adjustZoom:delta]; }
- (void)resetZoom { [_webVC resetZoom]; }
- (void)applyTheme:(PTThemeMode)mode { [_webVC applyTheme:mode]; }

@end

// MARK: - AppDelegate & Entry

@implementation PTAppDelegate {
    NSWindow *_window;
    PTReaderSplitViewController *_readerVC;
    NSMutableArray<NSURL *> *_pendingURLs;
    PTThemeMode _themeMode;
    NSMenu *_themeMenu;
}

- (instancetype)init {
    if ((self = [super init])) {
        _pendingURLs = [NSMutableArray array];
        _themeMode = (PTThemeMode)[[NSUserDefaults standardUserDefaults] integerForKey:PTThemeDefaultsKey];
    }
    return self;
}

- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    [self setupMenus];
    [self applyAppearance];
    NSURL *root = [self resolveInitialRoot];
    NSURL *initialFile = [self resolveInitialFileWithRoot:root];

    _readerVC = [[PTReaderSplitViewController alloc] initWithRootURL:root];
    _window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 1240, 820)
                                          styleMask:(NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable | NSWindowStyleMaskFullSizeContentView)
                                            backing:NSBackingStoreBuffered
                                              defer:NO];
    _window.title = @"PaperTrail Reader";
    _window.minSize = NSMakeSize(680, 420);
    _window.contentViewController = _readerVC;
    [_window center];
    [_window setFrameAutosaveName:@"PaperTrailReaderMainWindow"];
    [_window makeKeyAndOrderFront:nil];
    [NSApp activateIgnoringOtherApps:YES];

    NSURL *toOpen = _pendingURLs.firstObject ?: initialFile;
    if (toOpen) [_readerVC openURL:toOpen];
}

- (void)application:(NSApplication *)application openURLs:(NSArray<NSURL *> *)urls {
    NSURL *first = urls.firstObject;
    if (!first) return;
    if (_readerVC) [_readerVC openURL:first];
    else [_pendingURLs addObject:first];
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)sender {
    return YES;
}

- (NSURL *)resolveInitialRoot {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSArray<NSString *> *args = [NSProcessInfo processInfo].arguments;
    for (NSUInteger i = 1; i < args.count; i++) {
        NSString *arg = args[i];
        if ([arg hasPrefix:@"-"]) continue;
        NSURL *u = [NSURL fileURLWithPath:arg].URLByStandardizingPath;
        BOOL isDir = NO;
        if ([fm fileExistsAtPath:u.path isDirectory:&isDir]) {
            return isDir ? u : u.URLByDeletingLastPathComponent;
        }
    }
    return [NSURL fileURLWithPath:fm.currentDirectoryPath];
}

- (NSURL *)resolveInitialFileWithRoot:(NSURL *)root {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSArray<NSString *> *args = [NSProcessInfo processInfo].arguments;
    for (NSUInteger i = 1; i < args.count; i++) {
        NSString *arg = args[i];
        if ([arg hasPrefix:@"-"]) continue;
        NSURL *u = [NSURL fileURLWithPath:arg].URLByStandardizingPath;
        BOOL isDir = NO;
        if ([fm fileExistsAtPath:u.path isDirectory:&isDir] && !isDir) return u;
    }
    for (NSString *name in @[@"PLAN.md", @"README.md"]) {
        NSURL *candidate = [root URLByAppendingPathComponent:name];
        if ([fm fileExistsAtPath:candidate.path]) return candidate;
    }
    return nil;
}

- (void)setupMenus {
    NSMenu *mainMenu = [[NSMenu alloc] init];
    NSMenuItem *appItem = [[NSMenuItem alloc] init];
    [mainMenu addItem:appItem];
    NSMenu *appMenu = [[NSMenu alloc] init];
    [appMenu addItemWithTitle:@"Quit PaperTrail Reader" action:@selector(terminate:) keyEquivalent:@"q"];
    appItem.submenu = appMenu;

    NSMenuItem *fileItem = [[NSMenuItem alloc] init];
    [mainMenu addItem:fileItem];
    NSMenu *fileMenu = [[NSMenu alloc] initWithTitle:@"File"];
    [fileMenu addItemWithTitle:@"Open File or Folder…" action:@selector(openAction) keyEquivalent:@"o"];
    [fileMenu addItemWithTitle:@"Reload" action:@selector(reloadAction) keyEquivalent:@"r"];
    fileItem.submenu = fileMenu;

    NSMenuItem *editItem = [[NSMenuItem alloc] init];
    [mainMenu addItem:editItem];
    NSMenu *editMenu = [[NSMenu alloc] initWithTitle:@"Edit"];
    [editMenu addItemWithTitle:@"Undo" action:@selector(undo:) keyEquivalent:@"z"];
    [editMenu addItemWithTitle:@"Redo" action:@selector(redo:) keyEquivalent:@"Z"];
    [editMenu addItem:[NSMenuItem separatorItem]];
    [editMenu addItemWithTitle:@"Cut" action:@selector(cut:) keyEquivalent:@"x"];
    [editMenu addItemWithTitle:@"Copy" action:@selector(copy:) keyEquivalent:@"c"];
    [editMenu addItemWithTitle:@"Paste" action:@selector(paste:) keyEquivalent:@"v"];
    [editMenu addItemWithTitle:@"Delete" action:@selector(delete:) keyEquivalent:@""];
    [editMenu addItemWithTitle:@"Select All" action:@selector(selectAll:) keyEquivalent:@"a"];
    [editMenu addItem:[NSMenuItem separatorItem]];
    [editMenu addItemWithTitle:@"Find in Page…" action:@selector(findAction) keyEquivalent:@"f"];
    [editMenu addItemWithTitle:@"Filter Sidebar…" action:@selector(filterSidebarAction) keyEquivalent:@"l"];
    editItem.submenu = editMenu;

    NSMenuItem *viewItem = [[NSMenuItem alloc] init];
    [mainMenu addItem:viewItem];
    NSMenu *viewMenu = [[NSMenu alloc] initWithTitle:@"View"];
    [viewMenu addItemWithTitle:@"Toggle Sidebar" action:@selector(toggleSidebarAction) keyEquivalent:@"b"];
    [viewMenu addItem:[NSMenuItem separatorItem]];
    [viewMenu addItemWithTitle:@"Back" action:@selector(backAction) keyEquivalent:@"["];
    [viewMenu addItemWithTitle:@"Forward" action:@selector(forwardAction) keyEquivalent:@"]"];
    [viewMenu addItem:[NSMenuItem separatorItem]];
    [viewMenu addItemWithTitle:@"Zoom In" action:@selector(zoomInAction) keyEquivalent:@"+"];
    [viewMenu addItemWithTitle:@"Zoom Out" action:@selector(zoomOutAction) keyEquivalent:@"-"];
    [viewMenu addItemWithTitle:@"Actual Size" action:@selector(zoomResetAction) keyEquivalent:@"0"];
    [viewMenu addItem:[NSMenuItem separatorItem]];

    NSMenuItem *themeItem = [[NSMenuItem alloc] initWithTitle:@"Theme" action:nil keyEquivalent:@""];
    _themeMenu = [[NSMenu alloc] initWithTitle:@"Theme"];
    NSArray<NSString *> *themeTitles = @[@"System", @"Light", @"Dark"];
    for (NSInteger mode = 0; mode < (NSInteger)themeTitles.count; mode++) {
        NSMenuItem *item = [_themeMenu addItemWithTitle:themeTitles[(NSUInteger)mode]
                                                 action:@selector(themeAction:)
                                          keyEquivalent:@""];
        item.target = self;
        item.tag = mode;
        item.state = (mode == _themeMode) ? NSControlStateValueOn : NSControlStateValueOff;
    }
    themeItem.submenu = _themeMenu;
    [viewMenu addItem:themeItem];
    viewItem.submenu = viewMenu;

    NSApp.mainMenu = mainMenu;
}

- (void)openAction { [_readerVC promptOpen]; }
- (void)reloadAction { [_readerVC reloadCurrent]; }
- (void)findAction { [_readerVC focusFind]; }
- (void)filterSidebarAction { [_readerVC focusSidebarFilter]; }
- (void)toggleSidebarAction { [_readerVC toggleSidebar]; }
- (void)backAction { [_readerVC goBack]; }
- (void)forwardAction { [_readerVC goForward]; }
- (void)zoomInAction { [_readerVC adjustZoom:10]; }
- (void)zoomOutAction { [_readerVC adjustZoom:-10]; }
- (void)zoomResetAction { [_readerVC resetZoom]; }

- (void)applyAppearance {
    switch (_themeMode) {
        case PTThemeModeLight:
            NSApp.appearance = [NSAppearance appearanceNamed:NSAppearanceNameAqua];
            break;
        case PTThemeModeDark:
            NSApp.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
            break;
        default:
            NSApp.appearance = nil;
            break;
    }
}

- (void)themeAction:(NSMenuItem *)sender {
    _themeMode = (PTThemeMode)sender.tag;
    [[NSUserDefaults standardUserDefaults] setInteger:_themeMode forKey:PTThemeDefaultsKey];
    [self applyAppearance];
    [_readerVC applyTheme:_themeMode];
    for (NSMenuItem *item in _themeMenu.itemArray) {
        item.state = (item.tag == _themeMode) ? NSControlStateValueOn : NSControlStateValueOff;
    }
}

@end

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        NSApplication *app = [NSApplication sharedApplication];
        [app setActivationPolicy:NSApplicationActivationPolicyRegular];
        PTAppDelegate *delegate = [[PTAppDelegate alloc] init];
        app.delegate = delegate;
        [app run];
    }
    return 0;
}
