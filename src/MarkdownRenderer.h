#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface PTMarkdownRenderer : NSObject

+ (NSString *)renderDocumentWithMarkdown:(NSString *)markdown
                                   title:(NSString *)title
                             zoomPercent:(NSInteger)zoomPercent;

+ (NSString *)escapeHTML:(NSString *)text;
+ (NSString *)slugify:(NSString *)heading;

@end

NS_ASSUME_NONNULL_END
