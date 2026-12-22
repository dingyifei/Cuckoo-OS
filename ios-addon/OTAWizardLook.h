#import <Foundation/Foundation.h>
/* The wizard's look at the recovery backup on a host that asks first (TIOHostAsksFirst): the rules of OTAWizardModel.h, fed by the
 * status questions (TDPhoneBridge.h), also by those the wizard didn't ask. Nothing is stored; main thread only. */

/* lookNeeded, look, lookDevice, lookKnown, lookHold and startRefused for TIOOTAWizardSnapshot, and lookSeen for TIOOTALookGoOn. */
NSDictionary *TIOOTALookInputs(void);
/* "Check glasses": the tapped status question. nil when it is out, else why it isn't. */
NSString *TIOOTALookCheck(void);
/* The owner goes on without a good backup. `seen` is lookSeen of the inputs the page was drawn from when the owner tapped: the pair and the row.
 * The question after the tap can stay open for long; if either is another one by then, nothing is chosen. */
void TIOOTALookGoOn(NSDictionary *seen);
/* The page shows that the question's file is stuck: its glasses have to be asked again after RayNeo's restart, or an automatic question
 * would get stuck there too. */
void TIOOTALookStuckShown(void);
/* The one way to authorize an install. The confirm can stay open for minutes, so the look is judged again here, for the glasses whose
 * version was read last: the flash gate takes those. `authorize` is the gate's own check. Its YES empties the memory of known glasses,
 * because the glasses come back with other firmware. */
BOOL TIOOTALookAuthorize(BOOL(^authorize)(NSError **),NSError **error);
/* The name of the firmware that runs on the glasses, or that it is being read (FirmwareNames.h). For the card on the page only: it is no
 * input of the wizard and no check reads it. */
NSString *TIOOTALookFirmware(void);
