#import <Foundation/Foundation.h>
#import "KnowledgeClient.h"
#import "TIOKitModel.h"
#import "TIOLanguage.h"
#include <assert.h>
/* Host test of the Knowledge page's Agent list (KnowledgeClient.m): every agent is listed, only the one with an executor
 * (Codex) can be chosen, the others are greyed with the reason, and a pick of one without an executor stores nothing, so
 * it can never turn the knowledge tool off. Nothing here writes the knowledge settings: only refused picks are made. */

static void Choices(NSString *selected, NSInteger current){
 TIOKitChoiceModel *model=TIOKnowledgeAgentChoices(selected);
 NSArray<NSString *> *agents=TIOKnowledgeAgents();
 assert([[model.choices valueForKey:@"title"] isEqual:agents]&&model.current==current);
 for(NSInteger i=0;i<(NSInteger)agents.count;i++){
  TIOKitChoice *choice=model.choices[i];BOOL connected=TIOKnowledgeAgentConnected(agents[i]);
  assert(choice.available==connected&&[model canChoose:i]==connected);
  assert(connected?choice.detail==nil:[choice.detail isEqual:TIOText(@"knowledge.agent.notConnected")]);
  assert(connected?[model spokenValueAt:i]==nil:[[model spokenValueAt:i] isEqual:TIOText(@"knowledge.agent.notConnected")]);
 }
 // Picking an agent without an executor changes nothing.
 for(NSInteger i=1;i<(NSInteger)agents.count;i++)assert(![model choose:i]&&model.current==current);
}

int main(void){@autoreleasepool{
 // Five agents are listed and one has an executor behind the gateway.
 assert([TIOKnowledgeAgents() isEqual:(@[@"Codex",@"Claude Code",@"Hermes",@"WorkBuddy",@"OpenClaw"])]);
 assert([[TIOKnowledgeAgents() filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSString *name,NSDictionary *bindings){return TIOKnowledgeAgentConnected(name);}]] isEqual:@[@"Codex"]]);
 assert(!TIOKnowledgeAgentConnected(@"")&&!TIOKnowledgeAgentConnected(@"codex"));
 Choices(@"Codex",0);
 // An agent an earlier build let the user pick stays marked as the current one, with its reason, so the page says why
 // the tool is off; Codex can still be chosen.
 Choices(@"Hermes",2);
 assert([TIOKnowledgeAgentChoices(@"Hermes") canChoose:0]);
 Choices(@"Unknown",-1);Choices(nil,-1);
 // A pick of an agent without an executor is refused and stores nothing.
 NSString *before=TIOSelectedAgent();
 for(NSString *name in @[@"Claude Code",@"Hermes",@"WorkBuddy",@"OpenClaw",@"",@"codex"])assert(!TIOSelectKnowledgeAgent(name));
 assert([TIOSelectedAgent() isEqual:before]);
 // The words, in both languages.
 assert([TIOTextForLanguage(@"knowledge.agent.notConnected",@"en") isEqual:@"Not connected"]&&[TIOTextForLanguage(@"knowledge.agent.notConnected",@"zh") isEqual:@"未接入"]);
 NSString *en=TIOTextForLanguage(@"knowledge.agent.value.notConnected",@"en"),*zh=TIOTextForLanguage(@"knowledge.agent.value.notConnected",@"zh");
 NSString *english=[NSString stringWithFormat:en,@"Hermes"],*chinese=[NSString stringWithFormat:zh,@"Hermes"];
 assert([english isEqual:@"Hermes · Not connected"]&&[TIOKitSpoken(@[chinese]) isEqual:@"Hermes, 未接入"]);
 puts("PASS knowledge agents: five listed, only Codex can be chosen, the others greyed with the reason, a refused pick stores nothing");
}return 0;}
