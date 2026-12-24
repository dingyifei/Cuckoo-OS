#import <Foundation/Foundation.h>
NS_ASSUME_NONNULL_BEGIN
FOUNDATION_EXPORT NSDictionary *TIOWebSearchTool(void);
FOUNDATION_EXPORT NSDictionary *TIOTodoCreateTool(void);
FOUNDATION_EXPORT NSDictionary *TIOKnowledgeTool(BOOL statusOnly);
FOUNDATION_EXPORT NSDictionary * _Nullable TIOKnowledgeArguments(NSString *arguments,BOOL statusOnly);
FOUNDATION_EXPORT NSString * _Nullable TIOTodoToolTitle(NSString *arguments);
FOUNDATION_EXPORT NSString * _Nullable TIOWebSearchQuery(NSString *arguments);
FOUNDATION_EXPORT NSDictionary * _Nullable TIOWebSearchResults(NSData *data);
FOUNDATION_EXPORT NSString *TIOWebNetworkErrorMessage(BOOL search,NSError *error);
FOUNDATION_EXPORT NSString *TIOWebStatusText(NSString *key,NSString * _Nullable language);
FOUNDATION_EXPORT NSArray<NSString *> *TIOWebStatusKeys(void);
FOUNDATION_EXPORT NSString *TIOWebNetworkErrorMessageInLanguage(BOOL search,NSError *error,NSString * _Nullable language);
@interface TIOWebStream : NSObject
@property(nonatomic,readonly) BOOL done;
@property(nonatomic,readonly) BOOL failed;
@property(nonatomic,readonly) BOOL cut;                  // done because the answer reached its length limit
@property(nonatomic,readonly) NSString *answer;
@property(nonatomic,readonly) NSArray<NSDictionary *> *calls;
- (BOOL)append:(NSData *)data;
@end
// Public read-only search. All callbacks on main queue. No credential/log storage.
@interface TIOWebChatRequest : NSObject <NSURLSessionDataDelegate,NSURLSessionTaskDelegate>
@property(nonatomic,copy,nullable) void (^update)(NSString *,BOOL,NSString * _Nullable);
@property(nonatomic,readonly) NSUInteger searchCount;
@property(nonatomic,readonly) BOOL modelTransportFailed;
@property(nonatomic,copy,nullable) NSString *language;
@property(nonatomic,copy,nullable) NSString *historyText;  // what history keeps in place of the text on the glasses; nil: that text
// Installed by the phone integration only. Completion is metadata, never an
// invented success. At most one mutating call per user request; no auto retry.
@property(nonatomic,copy,nullable) void (^createTodo)(NSString *title, void (^completion)(NSDictionary *result));
@property(nonatomic,copy,nullable) void (^knowledgeQuery)(NSDictionary *input,BOOL statusOnly,void (^completion)(NSDictionary *result));
@property(nonatomic,copy,nullable) void (^cancelKnowledge)(void);
- (void)startEndpoint:(NSURL *)url key:(NSString *)key payload:(NSDictionary *)payload searchKey:(NSString *)searchKey;
- (void)cancel;
@end
NS_ASSUME_NONNULL_END
