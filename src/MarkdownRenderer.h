#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, PTThemeMode) {
    PTThemeModeSystem = 0,
    PTThemeModeLight,
    PTThemeModeDark
};

@interface PTMarkdownRenderer : NSObject

+ (NSString *)renderDocumentWithMarkdown:(NSString *)markdown
                                   title:(NSString *)title
                             zoomPercent:(NSInteger)zoomPercent
                                   theme:(PTThemeMode)theme;

+ (NSString *)escapeHTML:(NSString *)text;
+ (NSString *)slugify:(NSString *)heading;

@end

NS_ASSUME_NONNULL_END
