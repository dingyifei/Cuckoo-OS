#import <Foundation/Foundation.h>
@class TIOKitChoiceModel;
FOUNDATION_EXPORT NSString *TIOKnowledgeEndpoint(void);
FOUNDATION_EXPORT NSString *TIOSelectedAgent(void);
/* The agents the Knowledge page lists, in order, and whether one has an executor behind the gateway (only Codex today). */
FOUNDATION_EXPORT NSArray<NSString *> *TIOKnowledgeAgents(void);
FOUNDATION_EXPORT BOOL TIOKnowledgeAgentConnected(NSString *agent);
/* The Agent choice list: every agent, the ones without an executor greyed with the reason, the selected one current. */
FOUNDATION_EXPORT TIOKitChoiceModel *TIOKnowledgeAgentChoices(NSString *selected);
/* Stores the agent only when it is connected, so a pick can never turn the knowledge tool off; NO stores nothing. */
FOUNDATION_EXPORT BOOL TIOSelectKnowledgeAgent(NSString *agent);
FOUNDATION_EXPORT BOOL TIOKnowledgeEnabled(void);
FOUNDATION_EXPORT void TIOSetKnowledgeEnabled(BOOL enabled);
FOUNDATION_EXPORT BOOL TIOConfigureKnowledge(NSString *endpoint,NSString *token);
FOUNDATION_EXPORT NSDictionary *TIOKnowledgeSnapshot(void);
/* Reads Documents/TurboIOKnowledgeConnection.json (a regular file of at most 8 KB), deletes it, and stores the connection
 * when TIOConfigureKnowledge accepts it; a refused file is deleted too, so its token never stays outside the Keychain. */
FOUNDATION_EXPORT void TIOImportKnowledgeConnection(void);
@interface TIOKnowledgeClient:NSObject<NSURLSessionTaskDelegate>
@property(nonatomic) BOOL cancelled;
- (void)sources:(void(^)(NSDictionary *,NSString *))completion;
- (void)query:(NSDictionary *)input completion:(void(^)(NSDictionary *,NSString *))completion;
- (void)refreshLast:(void(^)(NSDictionary *,NSString *))completion;
- (void)cancel;
@end
