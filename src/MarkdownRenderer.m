#import "MarkdownRenderer.h"

static NSSet<NSString *> *PTKeywords(void) {
    static NSSet<NSString *> *set = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        set = [NSSet setWithArray:@[
            @"abstract", @"actual", @"annotation", @"as", @"break", @"by", @"catch", @"class",
            @"companion", @"const", @"constructor", @"continue", @"crossinline", @"data", @"do",
            @"else", @"enum", @"expect", @"external", @"false", @"final", @"finally", @"for",
            @"fun", @"if", @"import", @"in", @"infix", @"init", @"inline", @"inner", @"interface",
            @"internal", @"is", @"lateinit", @"noinline", @"null", @"object", @"open", @"operator",
            @"out", @"override", @"package", @"private", @"protected", @"public", @"reified",
            @"return", @"sealed", @"super", @"suspend", @"tailrec", @"this", @"throw", @"true",
            @"try", @"typealias", @"val", @"var", @"vararg", @"when", @"where", @"while",
            @"def", @"lambda", @"async", @"await", @"yield", @"from", @"with", @"self", @"None",
            @"True", @"False", @"let", @"func", @"struct", @"guard", @"defer", @"switch", @"case"
        ]];
    });
    return set;
}

static NSSet<NSString *> *PTDeclStarters(void) {
    static NSSet<NSString *> *set = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        set = [NSSet setWithArray:@[
            @"fun", @"class", @"interface", @"object", @"def", @"function", @"enum", @"struct", @"func"
        ]];
    });
    return set;
}

static BOOL PTIsWordStart(unichar c) {
    return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c == '_';
}

static BOOL PTIsWordChar(unichar c) {
    return PTIsWordStart(c) || (c >= '0' && c <= '9');
}

static BOOL PTIsDigit(unichar c) {
    return c >= '0' && c <= '9';
}

static BOOL PTIsSpace(unichar c) {
    return c == ' ' || c == '\t';
}

static NSString *PTSpan(NSString *cls, NSString *raw) {
    return [NSString stringWithFormat:@"<span class=\"%@\">%@</span>", cls, [PTMarkdownRenderer escapeHTML:raw]];
}

static NSString * _Nullable PTSanitizeHref(NSString *url) {
    NSString *trimmed = [url stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (trimmed.length == 0 || [trimmed hasPrefix:@"#"]) return url;
    NSRange colon = [trimmed rangeOfString:@":"];
    if (colon.location == NSNotFound) return url;
    NSString *prefix = [trimmed substringToIndex:colon.location];
    if ([prefix containsString:@"/"] || [prefix containsString:@"?"]) return url;
    NSSet<NSString *> *allowed = [NSSet setWithArray:@[@"http", @"https", @"mailto", @"tel", @"file"]];
    return [allowed containsObject:[prefix lowercaseString]] ? url : nil;
}

static NSString * _Nullable PTSanitizeImageSrc(NSString *url) {
    NSString *trimmed = [url stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (trimmed.length == 0) return nil;
    NSRange colon = [trimmed rangeOfString:@":"];
    if (colon.location == NSNotFound) return url;
    NSString *prefix = [trimmed substringToIndex:colon.location];
    if ([prefix containsString:@"/"] || [prefix containsString:@"?"]) return url;
    NSString *scheme = [prefix lowercaseString];
    if ([scheme isEqualToString:@"data"]) {
        NSString *rest = [[trimmed substringFromIndex:colon.location + 1] lowercaseString];
        return [rest hasPrefix:@"image/"] ? url : nil;
    }
    NSSet<NSString *> *allowed = [NSSet setWithArray:@[@"http", @"https", @"file"]];
    return [allowed containsObject:scheme] ? url : nil;
}

@implementation PTMarkdownRenderer

+ (NSString *)escapeHTML:(NSString *)text {
    if (text.length == 0) return @"";
    NSMutableString *out = [NSMutableString stringWithCapacity:text.length + 16];
    NSUInteger len = text.length;
    for (NSUInteger i = 0; i < len; i++) {
        unichar c = [text characterAtIndex:i];
        switch (c) {
            case '&': [out appendString:@"&amp;"]; break;
            case '<': [out appendString:@"&lt;"]; break;
            case '>': [out appendString:@"&gt;"]; break;
            case '"': [out appendString:@"&quot;"]; break;
            case '\'': [out appendString:@"&#39;"]; break;
            default: [out appendFormat:@"%C", c]; break;
        }
    }
    return out;
}

+ (NSString *)highlightCode:(NSString *)code lang:(NSString *)lang {
    NSString *lower = [[lang stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] lowercaseString];
    NSArray<NSString *> *lines = [code componentsSeparatedByString:@"\n"];
    NSSet<NSString *> *plain = [NSSet setWithArray:@[@"", @"text", @"txt", @"plain", @"output", @"console", @"log"]];
    if ([plain containsObject:lower]) {
        NSMutableArray<NSString *> *escaped = [NSMutableArray arrayWithCapacity:lines.count];
        for (NSString *line in lines) {
            [escaped addObject:[self escapeHTML:line]];
        }
        return [escaped componentsJoinedByString:@"\n"];
    }

    NSSet<NSString *> *hashLangs = [NSSet setWithArray:@[@"python", @"py", @"sh", @"bash", @"zsh", @"shell", @"yaml", @"yml", @"toml", @"ruby", @"rb"]];
    BOOL allowHash = [hashLangs containsObject:lower];
    BOOL inBlockComment = NO;
    NSSet<NSString *> *keywords = PTKeywords();
    NSSet<NSString *> *declStarters = PTDeclStarters();

    NSMutableArray<NSString *> *rendered = [NSMutableArray arrayWithCapacity:lines.count];
    for (NSString *line in lines) {
        NSUInteger n = line.length;
        NSUInteger i = 0;
        BOOL expectDecl = NO;
        NSMutableString *out = [NSMutableString stringWithCapacity:n * 2];

        if (inBlockComment) {
            NSRange close = [line rangeOfString:@"*/"];
            if (close.location == NSNotFound) {
                [out appendString:PTSpan(@"tok-com", line)];
                [rendered addObject:out];
                continue;
            }
            NSUInteger end = close.location + 2;
            [out appendString:PTSpan(@"tok-com", [line substringToIndex:end])];
            inBlockComment = NO;
            i = end;
        }

        while (i < n) {
            unichar c = [line characterAtIndex:i];
            if (c == '/' && i + 1 < n && [line characterAtIndex:i + 1] == '/') {
                [out appendString:PTSpan(@"tok-com", [line substringFromIndex:i])];
                break;
            }
            if (c == '/' && i + 1 < n && [line characterAtIndex:i + 1] == '*') {
                NSRange searchRange = NSMakeRange(i + 2, n - (i + 2));
                NSRange close = [line rangeOfString:@"*/" options:0 range:searchRange];
                if (close.location == NSNotFound) {
                    [out appendString:PTSpan(@"tok-com", [line substringFromIndex:i])];
                    inBlockComment = YES;
                    break;
                }
                NSUInteger end = close.location + 2;
                [out appendString:PTSpan(@"tok-com", [line substringWithRange:NSMakeRange(i, end - i)])];
                i = end;
                expectDecl = NO;
                continue;
            }
            if (allowHash && c == '#') {
                [out appendString:PTSpan(@"tok-com", [line substringFromIndex:i])];
                break;
            }
            if (c == '"' || c == '\'') {
                if (c == '"' && i + 2 < n && [line characterAtIndex:i + 1] == '"' && [line characterAtIndex:i + 2] == '"') {
                    NSRange close = [line rangeOfString:@"\"\"\"" options:0 range:NSMakeRange(i + 3, n - (i + 3))];
                    NSUInteger end = (close.location == NSNotFound) ? n : (close.location + 3);
                    [out appendString:PTSpan(@"tok-str", [line substringWithRange:NSMakeRange(i, end - i)])];
                    i = end;
                    expectDecl = NO;
                    continue;
                }
                NSUInteger j = i + 1;
                while (j < n) {
                    unichar sc = [line characterAtIndex:j];
                    if (sc == '\\' && j + 1 < n) {
                        j += 2;
                        continue;
                    }
                    j++;
                    if (sc == c) break;
                }
                [out appendString:PTSpan(@"tok-str", [line substringWithRange:NSMakeRange(i, j - i)])];
                i = j;
                expectDecl = NO;
                continue;
            }
            if (c == '@') {
                NSUInteger j = i + 1;
                while (j < n && PTIsWordChar([line characterAtIndex:j])) j++;
                if (j > i + 1) {
                    [out appendString:PTSpan(@"tok-ann", [line substringWithRange:NSMakeRange(i, j - i)])];
                    i = j;
                    expectDecl = NO;
                    continue;
                }
            }
            if (PTIsDigit(c) && (i == 0 || !PTIsWordChar([line characterAtIndex:i - 1]))) {
                NSUInteger j = i + 1;
                NSCharacterSet *numChars = [NSCharacterSet characterSetWithCharactersInString:@"0123456789_.xXaAbBcCdDeEfFlLuU"];
                while (j < n && [numChars characterIsMember:[line characterAtIndex:j]]) j++;
                [out appendString:PTSpan(@"tok-num", [line substringWithRange:NSMakeRange(i, j - i)])];
                i = j;
                expectDecl = NO;
                continue;
            }
            if (PTIsWordStart(c)) {
                NSUInteger j = i + 1;
                while (j < n && PTIsWordChar([line characterAtIndex:j])) j++;
                NSString *word = [line substringWithRange:NSMakeRange(i, j - i)];
                if (j < n && [line characterAtIndex:j] == '@') {
                    NSUInteger k = j + 1;
                    while (k < n && PTIsWordChar([line characterAtIndex:k])) k++;
                    [out appendString:PTSpan(@"tok-ann", [line substringWithRange:NSMakeRange(i, k - i)])];
                    i = k;
                    expectDecl = NO;
                    continue;
                }
                if ([keywords containsObject:word]) {
                    [out appendString:PTSpan(@"tok-kw", word)];
                    expectDecl = [declStarters containsObject:word] || (expectDecl && [keywords containsObject:word]);
                } else if (expectDecl) {
                    [out appendString:PTSpan(@"tok-decl", word)];
                    expectDecl = NO;
                } else {
                    [out appendString:[self escapeHTML:word]];
                }
                i = j;
                continue;
            }
            if (!PTIsSpace(c)) expectDecl = NO;
            [out appendString:[self escapeHTML:[line substringWithRange:NSMakeRange(i, 1)]]];
            i++;
        }
        [rendered addObject:out];
    }
    return [rendered componentsJoinedByString:@"\n"];
}

+ (NSString *)slugify:(NSString *)heading {
    NSRegularExpression *linkRe = [NSRegularExpression regularExpressionWithPattern:@"\\[([^\\]]*)\\]\\([^)]*\\)" options:0 error:nil];
    NSString *clean = [linkRe stringByReplacingMatchesInString:heading options:0 range:NSMakeRange(0, heading.length) withTemplate:@"$1"];
    NSRegularExpression *stripRe = [NSRegularExpression regularExpressionWithPattern:@"[`*_\\\\]" options:0 error:nil];
    clean = [[stripRe stringByReplacingMatchesInString:clean options:0 range:NSMakeRange(0, clean.length) withTemplate:@""] lowercaseString];

    NSMutableString *out = [NSMutableString stringWithCapacity:clean.length];
    NSCharacterSet *wordSet = [NSCharacterSet alphanumericCharacterSet];
    for (NSUInteger i = 0; i < clean.length; i++) {
        unichar c = [clean characterAtIndex:i];
        if ([wordSet characterIsMember:c] || c == '-' || c == '_') {
            [out appendFormat:@"%C", c];
        } else if (c == ' ') {
            [out appendString:@"-"];
        }
    }
    return out;
}

static NSInteger PTLeadingSpaces(NSString *line) {
    NSInteger count = 0;
    while (count < (NSInteger)line.length && [line characterAtIndex:count] == ' ') count++;
    return count;
}

static BOOL PTMatchFence(NSString *line, NSInteger *outIndent, unichar *outChar, NSInteger *outLen, NSString **outLang) {
    NSInteger indent = PTLeadingSpaces(line);
    if (indent >= (NSInteger)line.length) return NO;
    unichar ch = [line characterAtIndex:indent];
    if (ch != '`' && ch != '~') return NO;
    NSInteger cnt = 0;
    while (indent + cnt < (NSInteger)line.length && [line characterAtIndex:indent + cnt] == ch) cnt++;
    if (cnt < 3) return NO;
    NSString *lang = [[line substringFromIndex:indent + cnt] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    *outIndent = indent;
    *outChar = ch;
    *outLen = cnt;
    *outLang = lang;
    return YES;
}

static BOOL PTMatchHeading(NSString *line, NSInteger *outLevel, NSString **outTitle) {
    NSString *trimmed = [line stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    NSInteger hashes = 0;
    while (hashes < (NSInteger)trimmed.length && [trimmed characterAtIndex:hashes] == '#') hashes++;
    if (hashes < 1 || hashes > 6) return NO;
    if (hashes >= (NSInteger)trimmed.length || [trimmed characterAtIndex:hashes] != ' ') return NO;

    NSInteger len = (NSInteger)trimmed.length;
    NSInteger hashEnd = len;
    while (hashEnd > hashes && [trimmed characterAtIndex:hashEnd - 1] == '#') hashEnd--;
    NSInteger titleEnd = len;
    if (hashEnd < len) {
        NSInteger spaceEnd = hashEnd;
        while (spaceEnd > hashes && [trimmed characterAtIndex:spaceEnd - 1] == ' ') spaceEnd--;
        if (spaceEnd < hashEnd) titleEnd = spaceEnd;
    }
    NSString *title = [trimmed substringWithRange:NSMakeRange((NSUInteger)hashes, (NSUInteger)(titleEnd - hashes))];
    title = [title stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    *outLevel = hashes;
    *outTitle = title;
    return YES;
}

static BOOL PTIsHorizontalRule(NSString *trimmed) {
    NSMutableString *compact = [NSMutableString string];
    for (NSUInteger i = 0; i < trimmed.length; i++) {
        unichar c = [trimmed characterAtIndex:i];
        if (!PTIsSpace(c)) [compact appendFormat:@"%C", c];
    }
    if (compact.length < 3) return NO;
    unichar first = [compact characterAtIndex:0];
    if (first != '-' && first != '*' && first != '_') return NO;
    for (NSUInteger i = 1; i < compact.length; i++) {
        if ([compact characterAtIndex:i] != first) return NO;
    }
    return YES;
}

static NSArray<NSString *> *PTSplitTableRow(NSString *line) {
    NSString *s = [line stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    if ([s hasPrefix:@"|"]) s = [s substringFromIndex:1];
    if ([s hasSuffix:@"|"]) s = [s substringToIndex:s.length - 1];
    NSArray<NSString *> *raw = [s componentsSeparatedByString:@"|"];
    NSMutableArray<NSString *> *out = [NSMutableArray arrayWithCapacity:raw.count];
    for (NSString *cell in raw) {
        [out addObject:[cell stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]]];
    }
    return out;
}

static BOOL PTIsTableSeparator(NSString *line) {
    NSArray<NSString *> *cells = PTSplitTableRow(line);
    if (cells.count == 0) return NO;
    NSCharacterSet *colonSpace = [NSCharacterSet characterSetWithCharactersInString:@": "];
    for (NSString *cell in cells) {
        NSString *core = [cell stringByTrimmingCharactersInSet:colonSpace];
        if (core.length < 2) return NO;
        for (NSUInteger i = 0; i < core.length; i++) {
            if ([core characterAtIndex:i] != '-') return NO;
        }
    }
    return YES;
}

static BOOL PTMatchListItem(NSString *line, NSInteger *outIndent, BOOL *outOrdered, NSString **outBody) {
    NSInteger indent = PTLeadingSpaces(line);
    NSString *rest = [line substringFromIndex:indent];
    if ([rest hasPrefix:@"- "] || [rest hasPrefix:@"* "] || [rest hasPrefix:@"+ "]) {
        *outIndent = indent;
        *outOrdered = NO;
        *outBody = [rest substringFromIndex:2];
        return YES;
    }
    NSUInteger d = 0;
    while (d < rest.length && PTIsDigit([rest characterAtIndex:d])) d++;
    if (d > 0 && d + 1 < rest.length) {
        unichar punct = [rest characterAtIndex:d];
        unichar sp = [rest characterAtIndex:d + 1];
        if ((punct == '.' || punct == ')') && sp == ' ') {
            *outIndent = indent;
            *outOrdered = YES;
            *outBody = [rest substringFromIndex:d + 2];
            return YES;
        }
    }
    return NO;
}

static NSString * _Nullable PTMatchSummary(NSString *trimmed) {
    NSString *lower = [trimmed lowercaseString];
    if ([lower hasPrefix:@"<summary>"] && [lower hasSuffix:@"</summary>"] && trimmed.length >= 19) {
        return [trimmed substringWithRange:NSMakeRange(9, trimmed.length - 19)];
    }
    return nil;
}

static NSUInteger PTFindMarker(NSString *s, NSUInteger start, NSString *marker) {
    if (start >= s.length) return NSNotFound;
    NSRange r = [s rangeOfString:marker options:0 range:NSMakeRange(start, s.length - start)];
    return r.location;
}

static NSUInteger PTFindSingleMarker(NSString *s, NSUInteger start, unichar ch) {
    NSUInteger i = start;
    while (i < s.length) {
        unichar c = [s characterAtIndex:i];
        if (c == '\\') { i += 2; continue; }
        if (c == '`') {
            i++;
            while (i < s.length && [s characterAtIndex:i] != '`') i++;
            i++;
            continue;
        }
        if (c == ch && i > start && !PTIsSpace([s characterAtIndex:i - 1])) {
            return i;
        }
        i++;
    }
    return NSNotFound;
}

static NSString *PTSplitLinkTarget(NSString *raw) {
    NSString *t = [raw stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSInteger depth = 0;
    for (NSUInteger k = 0; k < t.length; k++) {
        unichar c = [t characterAtIndex:k];
        if (c == '(') depth++;
        else if (c == ')') depth--;
        else if ((c == ' ' || c == '\t') && depth == 0) {
            NSString *rest = [[t substringFromIndex:k] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            if ([rest hasPrefix:@"\""] || [rest hasPrefix:@"'"] || [rest hasPrefix:@"("]) {
                return [t substringToIndex:k];
            }
        }
    }
    return t;
}

static BOOL PTParseLink(NSString *s, NSUInteger bracketStart, NSString **outLabel, NSString **outURL, NSUInteger *outEnd) {
    NSUInteger i = bracketStart + 1;
    NSInteger depth = 1;
    while (i < s.length && depth > 0) {
        unichar c = [s characterAtIndex:i];
        if (c == '[') depth++;
        else if (c == ']') depth--;
        i++;
    }
    if (depth != 0 || i >= s.length || [s characterAtIndex:i] != '(') return NO;
    NSString *label = [s substringWithRange:NSMakeRange(bracketStart + 1, i - 1 - (bracketStart + 1))];
    NSUInteger j = i + 1;
    NSInteger parenDepth = 1;
    while (j < s.length && parenDepth > 0) {
        unichar c = [s characterAtIndex:j];
        if (c == '(') parenDepth++;
        else if (c == ')') parenDepth--;
        j++;
    }
    if (parenDepth != 0) return NO;
    *outLabel = label;
    NSString *rawTarget = [s substringWithRange:NSMakeRange(i + 1, j - 1 - (i + 1))];
    *outURL = PTSplitLinkTarget(rawTarget);
    *outEnd = j;
    return YES;
}

+ (NSString *)renderInline:(NSString *)text {
    NSRegularExpression *brRe = [NSRegularExpression regularExpressionWithPattern:@"<br\\s*/?>" options:NSRegularExpressionCaseInsensitive error:nil];
    NSString *s = [brRe stringByReplacingMatchesInString:text options:0 range:NSMakeRange(0, text.length) withTemplate:@"<br>"];
    NSUInteger n = s.length;
    NSUInteger i = 0;
    NSMutableString *out = [NSMutableString stringWithCapacity:n + 32];

    while (i < n) {
        unichar c = [s characterAtIndex:i];
        if (c == '\\' && i + 1 < n) {
            [out appendString:[self escapeHTML:[s substringWithRange:NSMakeRange(i + 1, 1)]]];
            i += 2;
            continue;
        }
        if (c == '`') {
            NSUInteger ticks = 0;
            while (i + ticks < n && [s characterAtIndex:i + ticks] == '`') ticks++;
            NSString *marker = [@"" stringByPaddingToLength:ticks withString:@"`" startingAtIndex:0];
            NSUInteger close = PTFindMarker(s, i + ticks, marker);
            if (close != NSNotFound) {
                NSString *inner = [[s substringWithRange:NSMakeRange(i + ticks, close - (i + ticks))] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
                [out appendFormat:@"<code>%@</code>", [self escapeHTML:inner]];
                i = close + ticks;
                continue;
            }
        }
        if (c == '<') {
            NSString *rest = [s substringFromIndex:i];
            NSString *restLower = [rest lowercaseString];
            BOOL matchedTag = NO;
            for (NSString *tag in @[@"<sup>", @"</sup>", @"<sub>", @"</sub>", @"<br>"]) {
                if ([restLower hasPrefix:tag]) {
                    [out appendString:tag];
                    i += tag.length;
                    matchedTag = YES;
                    break;
                }
            }
            if (matchedTag) continue;
        }
        if (c == '!' && i + 1 < n && [s characterAtIndex:i + 1] == '[') {
            NSString *lbl = nil, *url = nil;
            NSUInteger end = 0;
            if (PTParseLink(s, i + 1, &lbl, &url, &end)) {
                NSString *src = PTSanitizeImageSrc(url);
                if (src) {
                    [out appendFormat:@"<img src=\"%@\" alt=\"%@\" loading=\"lazy\">", [self escapeHTML:src], [self escapeHTML:lbl]];
                } else {
                    [out appendString:[self escapeHTML:lbl]];
                }
                i = end;
                continue;
            }
        }
        if (c == '[') {
            NSString *lbl = nil, *url = nil;
            NSUInteger end = 0;
            if (PTParseLink(s, i, &lbl, &url, &end)) {
                NSString *href = PTSanitizeHref(url);
                if (href) {
                    [out appendFormat:@"<a href=\"%@\">%@</a>", [self escapeHTML:href], [self renderInline:lbl]];
                } else {
                    [out appendString:[self renderInline:lbl]];
                }
                i = end;
                continue;
            }
        }
        if (c == '*' && i + 1 < n && [s characterAtIndex:i + 1] == '*') {
            NSUInteger close = PTFindMarker(s, i + 2, @"**");
            if (close != NSNotFound) {
                [out appendFormat:@"<strong>%@</strong>", [self renderInline:[s substringWithRange:NSMakeRange(i + 2, close - (i + 2))]]];
                i = close + 2;
                continue;
            }
        }
        if (c == '~' && i + 1 < n && [s characterAtIndex:i + 1] == '~') {
            NSUInteger close = PTFindMarker(s, i + 2, @"~~");
            if (close != NSNotFound) {
                [out appendFormat:@"<del>%@</del>", [self renderInline:[s substringWithRange:NSMakeRange(i + 2, close - (i + 2))]]];
                i = close + 2;
                continue;
            }
        }
        if (c == '*' && i + 1 < n && !PTIsSpace([s characterAtIndex:i + 1])) {
            NSUInteger close = PTFindSingleMarker(s, i + 1, '*');
            if (close != NSNotFound) {
                [out appendFormat:@"<em>%@</em>", [self renderInline:[s substringWithRange:NSMakeRange(i + 1, close - (i + 1))]]];
                i = close + 1;
                continue;
            }
        }
        if (c == '_' && i + 1 < n && !PTIsSpace([s characterAtIndex:i + 1]) &&
            (i == 0 || !PTIsWordChar([s characterAtIndex:i - 1]))) {
            NSUInteger close = PTFindSingleMarker(s, i + 1, '_');
            if (close != NSNotFound && (close + 1 >= n || !PTIsWordChar([s characterAtIndex:close + 1]))) {
                [out appendFormat:@"<em>%@</em>", [self renderInline:[s substringWithRange:NSMakeRange(i + 1, close - (i + 1))]]];
                i = close + 1;
                continue;
            }
        }
        [out appendString:[self escapeHTML:[s substringWithRange:NSMakeRange(i, 1)]]];
        i++;
    }
    return out;
}

+ (NSString *)parseListFromLines:(NSArray<NSString *> *)lines startIndex:(NSInteger)start outNext:(NSInteger *)outNext {
    NSInteger baseIndent = 0;
    BOOL isOrdered = NO;
    NSString *firstBody = nil;
    if (!PTMatchListItem(lines[start], &baseIndent, &isOrdered, &firstBody)) {
        *outNext = start;
        return @"";
    }
    NSString *tag = isOrdered ? @"ol" : @"ul";
    NSMutableString *html = [NSMutableString stringWithFormat:@"<%@>", tag];
    NSInteger i = start;
    NSInteger n = lines.count;

    while (i < n) {
        NSString *cur = lines[i];
        NSString *curTrim = [cur stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        if (curTrim.length == 0) {
            NSInteger nextInd = 0; BOOL nextOrd = NO; NSString *nextBody = nil;
            if (i + 1 < n && PTMatchListItem(lines[i + 1], &nextInd, &nextOrd, &nextBody) && nextInd >= baseIndent) {
                i++;
                continue;
            }
            break;
        }
        NSInteger itemInd = 0; BOOL itemOrd = NO; NSString *itemBody = nil;
        if (!PTMatchListItem(cur, &itemInd, &itemOrd, &itemBody)) break;
        if (itemInd < baseIndent || (itemInd == baseIndent && itemOrd != isOrdered)) break;

        if (itemInd > baseIndent) {
            NSInteger nextI = i;
            NSString *nested = [self parseListFromLines:lines startIndex:i outNext:&nextI];
            if ([html hasSuffix:@"</li>"]) {
                [html deleteCharactersInRange:NSMakeRange(html.length - 5, 5)];
                [html appendFormat:@"%@</li>", nested];
            } else {
                [html appendFormat:@"<li>%@</li>", nested];
            }
            i = nextI;
            continue;
        }

        NSMutableArray<NSString *> *parts = [NSMutableArray arrayWithObject:itemBody];
        i++;
        while (i < n) {
            NSString *cont = lines[i];
            NSString *contTrim = [cont stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
            if (contTrim.length == 0) break;
            NSInteger dummyI = 0; BOOL dummyO = NO; NSString *dummyB = nil;
            NSInteger fI = 0, fL = 0; unichar fC = 0; NSString *fLang = nil;
            NSInteger hL = 0; NSString *hT = nil;
            if (PTMatchListItem(cont, &dummyI, &dummyO, &dummyB) ||
                PTMatchFence(cont, &fI, &fC, &fL, &fLang) ||
                PTMatchHeading(cont, &hL, &hT) ||
                [contTrim hasPrefix:@">"] || [contTrim hasPrefix:@"|"]) {
                break;
            }
            if (PTLeadingSpaces(cont) > baseIndent) {
                [parts addObject:contTrim];
                i++;
            } else {
                break;
            }
        }

        NSString *joined = [parts componentsJoinedByString:@" "];
        if ([joined hasPrefix:@"[ ] "]) {
            [html appendFormat:@"<li><input type=\"checkbox\" disabled>%@</li>", [self renderInline:[joined substringFromIndex:4]]];
        } else if ([joined hasPrefix:@"[x] "] || [joined hasPrefix:@"[X] "]) {
            [html appendFormat:@"<li><input type=\"checkbox\" checked disabled>%@</li>", [self renderInline:[joined substringFromIndex:4]]];
        } else {
            [html appendFormat:@"<li>%@</li>", [self renderInline:joined]];
        }

        if (i < n) {
            NSInteger nextInd = 0; BOOL nextOrd = NO; NSString *nextBody = nil;
            if (PTMatchListItem(lines[i], &nextInd, &nextOrd, &nextBody) && nextInd > baseIndent) {
                NSInteger nextI = i;
                NSString *nested = [self parseListFromLines:lines startIndex:i outNext:&nextI];
                [html deleteCharactersInRange:NSMakeRange(html.length - 5, 5)];
                [html appendFormat:@"%@</li>", nested];
                i = nextI;
            }
        }
    }
    [html appendFormat:@"</%@>", tag];
    *outNext = i;
    return html;
}

+ (NSString *)renderBlocks:(NSString *)markdown {
    NSString *norm = [markdown stringByReplacingOccurrencesOfString:@"\r\n" withString:@"\n"];
    NSArray<NSString *> *lines = [norm componentsSeparatedByString:@"\n"];
    NSMutableArray<NSString *> *out = [NSMutableArray array];
    NSMutableDictionary<NSString *, NSNumber *> *slugCounts = [NSMutableDictionary dictionary];
    NSInteger n = lines.count;
    NSInteger i = 0;

    while (i < n) {
        NSString *line = lines[i];
        NSString *trimmed = [line stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        if (trimmed.length == 0) { i++; continue; }

        NSString *lowerTrim = [trimmed lowercaseString];
        if ([lowerTrim hasPrefix:@"<details"]) { [out addObject:@"<details>"]; i++; continue; }
        if ([lowerTrim isEqualToString:@"</details>"]) { [out addObject:@"</details>"]; i++; continue; }
        NSString *summary = PTMatchSummary(trimmed);
        if (summary != nil) {
            [out addObject:[NSString stringWithFormat:@"<summary>%@</summary>", [self renderInline:summary]]];
            i++;
            continue;
        }

        NSInteger fIndent = 0, fLen = 0; unichar fChar = 0; NSString *fLang = nil;
        if (PTMatchFence(line, &fIndent, &fChar, &fLen, &fLang)) {
            NSString *endFence = [@"" stringByPaddingToLength:fLen withString:[NSString stringWithFormat:@"%C", fChar] startingAtIndex:0];
            NSMutableArray<NSString *> *codeLines = [NSMutableArray array];
            i++;
            while (i < n) {
                NSString *cur = lines[i];
                NSString *curTrim = [cur stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
                if ([curTrim hasPrefix:endFence]) {
                    BOOL allMarker = YES;
                    for (NSUInteger k = 0; k < curTrim.length; k++) {
                        unichar mc = [curTrim characterAtIndex:k];
                        if (mc != fChar && !PTIsSpace(mc)) { allMarker = NO; break; }
                    }
                    if (allMarker) break;
                }
                NSInteger lead = MIN(PTLeadingSpaces(cur), fIndent);
                [codeLines addObject:[cur substringFromIndex:lead]];
                i++;
            }
            NSString *rawCode = [codeLines componentsJoinedByString:@"\n"];
            NSString *highlighted = [self highlightCode:rawCode lang:fLang];
            NSString *label = fLang.length == 0 ? @"text" : [self escapeHTML:fLang];
            [out addObject:[NSString stringWithFormat:
                @"<div class=\"code-wrap\"><div class=\"code-head\"><span>%@</span><button class=\"copy-btn\" onclick=\"copyCode(this)\">Copy</button></div><pre><code>%@</code></pre></div>",
                label, highlighted]];
            i++;
            continue;
        }

        NSInteger hLevel = 0; NSString *hTitle = nil;
        if (PTMatchHeading(line, &hLevel, &hTitle)) {
            NSString *base = [self slugify:hTitle];
            NSInteger count = slugCounts[base].integerValue;
            NSString *hid = count == 0 ? base : [NSString stringWithFormat:@"%@-%ld", base, (long)count];
            slugCounts[base] = @(count + 1);
            [out addObject:[NSString stringWithFormat:@"<h%ld id=\"%@\">%@</h%ld>", (long)hLevel, [self escapeHTML:hid], [self renderInline:hTitle], (long)hLevel]];
            i++;
            continue;
        }

        if (PTIsHorizontalRule(trimmed)) {
            [out addObject:@"<hr>"];
            i++;
            continue;
        }

        if ([trimmed hasPrefix:@"|"] && i + 1 < n && PTIsTableSeparator(lines[i + 1])) {
            NSArray<NSString *> *headers = PTSplitTableRow(lines[i]);
            NSArray<NSString *> *seps = PTSplitTableRow(lines[i + 1]);
            NSMutableArray<NSString *> *aligns = [NSMutableArray arrayWithCapacity:headers.count];
            for (NSString *cell in seps) {
                BOOL l = [cell hasPrefix:@":"];
                BOOL r = [cell hasSuffix:@":"];
                [aligns addObject:(l && r) ? @"center" : (r ? @"right" : @"left")];
            }
            while (aligns.count < headers.count) [aligns addObject:@"left"];

            NSMutableArray<NSArray<NSString *> *> *rows = [NSMutableArray array];
            i += 2;
            while (i < n && [[lines[i] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]] hasPrefix:@"|"]) {
                [rows addObject:PTSplitTableRow(lines[i])];
                i++;
            }

            NSMutableString *tbl = [NSMutableString stringWithString:@"<table><thead><tr>"];
            for (NSUInteger col = 0; col < headers.count; col++) {
                [tbl appendFormat:@"<th style=\"text-align:%@\">%@</th>", aligns[col], [self renderInline:headers[col]]];
            }
            [tbl appendString:@"</tr></thead><tbody>"];
            for (NSArray<NSString *> *row in rows) {
                [tbl appendString:@"<tr>"];
                for (NSUInteger col = 0; col < headers.count; col++) {
                    NSString *cell = col < row.count ? row[col] : @"";
                    [tbl appendFormat:@"<td style=\"text-align:%@\">%@</td>", aligns[col], [self renderInline:cell]];
                }
                [tbl appendString:@"</tr>"];
            }
            [tbl appendString:@"</tbody></table>"];
            [out addObject:tbl];
            continue;
        }

        if ([trimmed hasPrefix:@">"]) {
            NSMutableArray<NSString *> *quoteLines = [NSMutableArray array];
            while (i < n && [[lines[i] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]] hasPrefix:@">"]) {
                NSString *q = [[lines[i] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]] substringFromIndex:1];
                if ([q hasPrefix:@" "]) q = [q substringFromIndex:1];
                [quoteLines addObject:q];
                i++;
            }
            [out addObject:[NSString stringWithFormat:@"<blockquote>%@</blockquote>", [self renderBlocks:[quoteLines componentsJoinedByString:@"\n"]]]];
            continue;
        }

        NSInteger lInd = 0; BOOL lOrd = NO; NSString *lBody = nil;
        if (PTMatchListItem(line, &lInd, &lOrd, &lBody)) {
            NSInteger nextI = i;
            [out addObject:[self parseListFromLines:lines startIndex:i outNext:&nextI]];
            i = nextI;
            continue;
        }

        NSMutableArray<NSString *> *para = [NSMutableArray arrayWithObject:trimmed];
        while (i + 1 < n) {
            NSString *next = lines[i + 1];
            NSString *nextTrim = [next stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
            NSString *nextLower = [nextTrim lowercaseString];
            NSInteger dI = 0, dL = 0; unichar dC = 0; NSString *dS = nil; BOOL dO = NO;
            if (nextTrim.length == 0 ||
                PTMatchFence(next, &dI, &dC, &dL, &dS) ||
                PTMatchHeading(next, &dI, &dS) ||
                PTIsHorizontalRule(nextTrim) ||
                [nextTrim hasPrefix:@">"] ||
                [nextTrim hasPrefix:@"|"] ||
                PTMatchListItem(next, &dI, &dO, &dS) ||
                [nextLower hasPrefix:@"<details"] ||
                [nextLower isEqualToString:@"</details>"] ||
                PTMatchSummary(nextTrim) != nil) {
                break;
            }
            [para addObject:nextTrim];
            i++;
        }
        [out addObject:[NSString stringWithFormat:@"<p>%@</p>", [self renderInline:[para componentsJoinedByString:@" "]]]];
        i++;
    }
    return [out componentsJoinedByString:@"\n"];
}

+ (NSString *)renderDocumentWithMarkdown:(NSString *)markdown
                                   title:(NSString *)title
                             zoomPercent:(NSInteger)zoomPercent
                                   theme:(PTThemeMode)theme {
    NSString *body = [self renderBlocks:markdown];
    NSString *escapedTitle = [self escapeHTML:title];
    double baseFont = MAX(11.0, 15.0 * (double)zoomPercent / 100.0);

    NSString *darkVars = @"color-scheme:dark;--bg:#0f1117;--surface:#161b24;--surface-2:#1d2430;--border:#2a3342;"
        "--text:#e4e8f0;--muted:#94a0b5;--accent:#7da0f5;--code-fg:#c9b5ff;--kw:#8cd164;--str:#e6ac67;"
        "--num:#b99eff;--com:#7f8a9e;--ann:#e6ac67;--decl:#7da0f5;";
    NSString *lightVars = @"color-scheme:light;--bg:#ffffff;--surface:#f6f8fa;--surface-2:#eef2f6;--border:#d8dee8;"
        "--text:#1b2230;--muted:#5b667a;--accent:#2457d6;--code-fg:#6b38d4;--kw:#2c7a2c;--str:#9a5b13;--num:#6b38d4;"
        "--com:#6e7787;--ann:#9a5b13;--decl:#1d4ed8;";

    NSString *themeAttr = @"";
    if (theme == PTThemeModeLight) themeAttr = @" data-theme=\"light\"";
    else if (theme == PTThemeModeDark) themeAttr = @" data-theme=\"dark\"";

    NSString *style = [NSString stringWithFormat:
        @"<style>:root{%@}"
         "@media(prefers-color-scheme:light){:root:not([data-theme]){%@}}"
         ":root[data-theme=\"light\"]{%@}"
         ":root[data-theme=\"dark\"]{%@}"
         "*{box-sizing:border-box;}"
         "html,body{margin:0;padding:0;background:var(--bg);color:var(--text);"
         "font-family:-apple-system,BlinkMacSystemFont,\"SF Pro Text\",\"Helvetica Neue\",sans-serif;"
         "font-size:%.1fpx;line-height:1.65;-webkit-font-smoothing:antialiased;}"
         "main{width:100%%;max-width:none;padding:26px 36px 72px 36px;}"
         "h1,h2,h3,h4,h5,h6{margin:1.35em 0 0.55em 0;line-height:1.28;font-weight:650;letter-spacing:-0.01em;}"
         "h1{font-size:1.85em;margin-top:0;padding-bottom:0.3em;border-bottom:1px solid var(--border);}"
         "h2{font-size:1.42em;padding-bottom:0.25em;border-bottom:1px solid var(--border);}"
         "h3{font-size:1.18em;}h4{font-size:1.04em;color:var(--muted);}"
         "p{margin:0 0 0.95em 0;}a{color:var(--accent);text-decoration:none;}a:hover{text-decoration:underline;}"
         "img{max-width:100%%;height:auto;border-radius:6px;vertical-align:middle;}"
         "ul,ol{margin:0 0 1em 0;padding-left:1.55em;}li{margin:0.25em 0;}"
         "li input[type=\"checkbox\"]{margin-right:0.45em;accent-color:var(--accent);pointer-events:none;}"
         "hr{border:none;border-top:1px solid var(--border);margin:1.6em 0;}"
         "blockquote{margin:0 0 1em 0;padding:0.5em 1em;border-left:3px solid var(--accent);background:var(--surface);border-radius:0 6px 6px 0;}"
         "blockquote p:last-child{margin-bottom:0;}"
         "code{font-family:\"SF Mono\",Menlo,Monaco,ui-monospace,monospace;font-size:0.89em;background:var(--surface-2);color:var(--code-fg);padding:0.14em 0.38em;border-radius:5px;}"
         ".code-wrap{position:relative;margin:0 0 1.15em 0;background:var(--surface);border:1px solid var(--border);border-radius:8px;overflow:hidden;}"
         ".code-head{display:flex;justify-content:space-between;align-items:center;padding:5px 12px;background:var(--surface-2);border-bottom:1px solid var(--border);font-size:0.78em;color:var(--muted);font-family:\"SF Mono\",Menlo,Monaco,ui-monospace,monospace;}"
         ".copy-btn{background:transparent;border:1px solid var(--border);color:var(--muted);border-radius:5px;padding:2px 8px;font-size:0.95em;cursor:pointer;}"
         ".copy-btn:hover{color:var(--text);border-color:var(--accent);}"
         "pre{margin:0;padding:13px 16px;overflow-x:auto;font-family:\"SF Mono\",Menlo,Monaco,ui-monospace,monospace;font-size:0.89em;line-height:1.5;tab-size:4;}"
         "pre code{background:transparent;color:inherit;padding:0;font-size:inherit;}"
         ".tok-kw{color:var(--kw);font-weight:500;}.tok-str{color:var(--str);}.tok-num{color:var(--num);}"
         ".tok-com{color:var(--com);font-style:italic;}.tok-ann{color:var(--ann);}.tok-decl{color:var(--decl);}"
         "table{width:100%%;border-collapse:collapse;margin:0 0 1.15em 0;display:block;overflow-x:auto;}"
         "th,td{border:1px solid var(--border);padding:8px 12px;vertical-align:top;}"
         "th{background:var(--surface-2);font-weight:600;}"
         "tr:nth-child(even) td{background:color-mix(in srgb,var(--surface) 60%%,transparent);}"
         "details{margin:0 0 1em 0;padding:10px 14px;background:var(--surface);border:1px solid var(--border);border-radius:8px;}"
         "summary{cursor:pointer;font-weight:600;user-select:none;}details[open] summary{margin-bottom:0.65em;}"
         "</style>",
        darkVars, lightVars, lightVars, darkVars, baseFont];

    return [NSString stringWithFormat:
        @"<!doctype html><html%@><head><meta charset=\"utf-8\">"
         "<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">"
         "<title>%@</title>%@</head><body><main>%@</main>"
         "<script>function copyCode(btn){const c=btn.closest('.code-wrap').querySelector('pre code').innerText;"
         "navigator.clipboard?.writeText(c).then(()=>{btn.textContent='Copied';setTimeout(()=>{btn.textContent='Copy';},1200);});}"
         "</script></body></html>",
        themeAttr, escapedTitle, style, body];
}

@end
