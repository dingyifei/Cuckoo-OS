/* Glasses › Dashboard: the page with the picture and the list of pages, and under it Main, a side page and the block chooser. Every change goes
 * into the draft on the phone at once (BoardDraft.h) and by the rules of BoardEdit.h. The first page reads the layout from the glasses when it is
 * opened and sends or resets it on a tap (BoardLink.h); what it says about that comes from BoardWords.h. */
#import "BoardUI.h"
#import "BoardDraft.h"
#import "BoardEdit.h"
#import "BoardLensView.h"
#import "BoardLink.h"
#import "BoardSend.h"
#import "BoardWidgets.h"
#import "BoardWords.h"
#import "AppPresence.h"
#import "ResearchUI.h"
#import "TDPhoneBridge.h"
#import "TIOConfirm.h"
#import "TIODesign.h"
#import "TIOKit.h"
#import "TIOLanguage.h"

static BOOL LargeText(UITraitCollection *t){return UIContentSizeCategoryIsAccessibilityCategory(t.preferredContentSizeCategory);}
static NSIndexPath *At(NSInteger row,NSInteger section){return [NSIndexPath indexPathForRow:row inSection:section];}

#pragma mark What the pages of a visit share

/* The draft, and which draft it is. Another pair of glasses or a layout read from them can put another one in its place while a page, a question or
 * a list of choices is open; what was made for the old one then does nothing. */
@interface TIOBoardDesk:NSObject
- (instancetype)initWithDrafts:(TIOBoardDraft *)drafts;
@property(nonatomic,readonly) TIOBoardDraft *drafts;
@property(nonatomic,readonly) const TIOBoardLayout *layout;
@property(nonatomic,readonly) NSUInteger turn;      /* goes up when the draft is replaced by somebody else */
@property(nonatomic,copy) void(^replaced)(void);
@property(nonatomic,copy) NSDate *(^now)(void);     /* for the pictures; nil: the phone's clock */
@property(nonatomic,copy) BOOL(^locked)(void);      /* the draft is on its way to the glasses, or about to be reset: no edits */
@property(nonatomic,copy) void(^edited)(void);
@property(nonatomic,copy) TIOBoardSong(^song)(void);   /* whether the connected glasses can show the iPhone's song; nil: not known */
/* Looks whether the draft is still the one of this turn. */
- (BOOL)stands:(NSUInteger)turn;
/* Changes the draft of this turn. NO: it was replaced, or change refused. */
- (BOOL)edit:(NSUInteger)turn by:(BOOL(^)(TIOBoardLayout *layout))change;
@end
@implementation TIOBoardDesk{TIOBoardLayout _seen;NSUInteger _opened;}
- (instancetype)initWithDrafts:(TIOBoardDraft *)drafts{if((self=[super init])){_drafts=drafts;_seen=drafts.draft;_opened=drafts.opened;}return self;}
- (const TIOBoardLayout *)layout{return &_seen;}
- (BOOL)stands:(NSUInteger)turn{
 TIOBoardLayout now=_drafts.draft;
 /* Another pair's draft is another one also when it looks the same: a question about a reset was about the first pair. */
 if(memcmp(&now,&_seen,sizeof now)||_opened!=_drafts.opened){_seen=now;_opened=_drafts.opened;_turn++;if(_replaced)_replaced();}
 return turn==_turn;
}
- (BOOL)edit:(NSUInteger)turn by:(BOOL(^)(TIOBoardLayout *))change{
 if(![self stands:turn]||(_locked&&_locked()))return NO;
 TIOBoardLayout next=_seen;if(!change(&next))return NO;
 _seen=next;[_drafts setDraft:&next];if(_edited)_edited();return YES;
}
@end

#pragma mark A page as groups of rows

@interface TIOBoardRow:NSObject
@property(nonatomic,copy) NSString *key,*kind;
@property(nonatomic,copy) NSArray *shown;                 /* all that the row shows: when it changes the row is drawn again */
@property(nonatomic) NSInteger on;                        /* a switch's state, else 0; the switch itself is ahead of it under a finger */
@property(nonatomic,copy) void(^fill)(UITableViewCell *);
@property(nonatomic,copy) void(^tap)(void);
@property(nonatomic,strong) UITableViewCell *cell;        /* a row with a view of its own, which the page keeps up to date */
@property(nonatomic,copy) NSArray<UIAccessibilityCustomAction *> *actions;
@end
@implementation TIOBoardRow
@end
static TIOBoardRow *Row(NSString *kind,NSString *key,NSArray *shown,void(^fill)(UITableViewCell *),void(^tap)(void)){
 TIOBoardRow *r=[TIOBoardRow new];r.kind=kind;r.key=key;r.shown=shown;r.fill=fill;r.tap=tap;return r;
}
static TIOBoardRow *ValueRow(NSString *key,NSString *title,NSString *value,NSString *detail,void(^tap)(void)){
 return Row(@"value",key,@[title,value?:@"",detail?:@""],^(UITableViewCell *c){TIOKitValueRow(c,title,value);TIOKitRowSetDetail(c,detail);},tap);
}
static TIOBoardRow *SwitchRow(NSString *key,NSString *title,NSString *detail,BOOL on,void(^changed)(BOOL on)){
 TIOBoardRow *r=Row(@"switch",key,@[title,detail?:@""],^(UITableViewCell *c){TIOKitSwitchRow(c,title,on,changed);TIOKitRowSetDetail(c,detail);},nil);r.on=on;return r;
}
static TIOBoardRow *UnavailableRow(NSString *key,NSString *title,NSString *reason){return Row(@"unavailable",key,@[title,reason],^(UITableViewCell *c){TIOKitUnavailableRow(c,title,reason);},nil);}
static TIOBoardRow *ActionRow(NSString *key,NSString *title,void(^tap)(void)){return Row(@"action",key,@[title],^(UITableViewCell *c){TIOKitActionRow(c,title);},tap);}
static TIOBoardRow *DestructiveRow(NSString *key,NSString *title,void(^tap)(void)){return Row(@"destructive",key,@[title],^(UITableViewCell *c){TIOKitDestructiveRow(c,title);},tap);}
/* One of a list of options, as TIOKitChoiceController shows them. no: why it can't be chosen. */
static TIOBoardRow *OptionRow(NSString *key,NSString *title,NSString *detail,BOOL current,NSString *no,void(^tap)(void)){
 TIOKitChoice *option=no?[TIOKitChoice unavailableChoiceWithTitle:title reason:no]:[TIOKitChoice choiceWithTitle:title detail:detail];
 TIOKitChoiceModel *model=[[TIOKitChoiceModel alloc]initWithChoices:@[option] current:current?0:-1];
 return Row(@"option",key,@[title,option.detail?:@"",@(current),@(!no)],^(UITableViewCell *c){
  c.textLabel.text=title;c.detailTextLabel.text=option.detail;c.accessoryType=current?UITableViewCellAccessoryCheckmark:UITableViewCellAccessoryNone;
  c.userInteractionEnabled=!no;c.selectionStyle=no?UITableViewCellSelectionStyleNone:UITableViewCellSelectionStyleDefault;
  c.isAccessibilityElement=YES;c.accessibilityLabel=[model spokenLabelAt:0];c.accessibilityValue=[model spokenValueAt:0];
  c.accessibilityTraits=UIAccessibilityTraitButton|(current?UIAccessibilityTraitSelected:0)|(no?UIAccessibilityTraitNotEnabled:0);
  TIODesignStyleRow(c);
 },no?nil:tap);
}
static TIOBoardRow *OwnRow(NSString *key,UITableViewCell *cell){TIOBoardRow *r=Row(@"own",key,@[],nil,nil);r.cell=cell;return r;}

@interface TIOBoardGroup:NSObject
@property(nonatomic,copy) NSString *header,*footer;
@property(nonatomic,copy) NSArray<TIOBoardRow *> *rows;
@end
@implementation TIOBoardGroup
@end
static TIOBoardGroup *Group(NSString *header,NSArray<TIOBoardRow *> *rows,NSString *footer){
 TIOBoardGroup *g=[TIOBoardGroup new];g.header=header;g.rows=rows;g.footer=footer;return g;
}

/* A cell whose text of an option goes under its title. */
@interface TIOBoardOptionCell:UITableViewCell
@end
@implementation TIOBoardOptionCell
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)identifier{(void)style;return [super initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:identifier];}
@end

@interface TIOBoardList:UITableViewController
- (instancetype)initWithDesk:(TIOBoardDesk *)desk;
@property(nonatomic,readonly) TIOBoardDesk *desk;
@property(nonatomic) NSUInteger turn;                  /* the draft this page is about */
@property(nonatomic,readonly) NSArray<TIOBoardGroup *> *drawn;
- (NSArray<TIOBoardGroup *> *)groups;                  /* what the page shows now */
@property(nonatomic) BOOL taller;                      /* a row with a view of its own has another height: refresh measures it */
- (void)measure;
- (void)refresh;                                       /* only what changed is drawn again, so VoiceOver keeps its place */
- (void)words;                                         /* the texts that stay: on opening, and when the language changes */
/* What this page is about is no longer there: another draft took its place, or its page was deleted. It then keeps the rows that it had, does
 * nothing any more, and leaves; also when UIKit shows it after all, because the way back was asked for while it was still coming. */
- (BOOL)gone;
- (BOOL)edit:(BOOL(^)(TIOBoardLayout *layout))change;  /* and shows it */
/* Asks; without a question it goes on at once. The answer counts for the draft that was asked about. */
- (void)ask:(TIOBoardAsk *)ask then:(void(^)(NSInteger option))chosen;
/* Opens a list of options; change gets the one that was chosen. */
- (void)choose:(NSString *)title footer:(NSString *)footer from:(NSArray<TIOKitChoice *> *)choices current:(NSInteger)current then:(BOOL(^)(TIOBoardLayout *layout,NSInteger index))change;
@end
@implementation TIOBoardList
- (instancetype)initWithDesk:(TIOBoardDesk *)desk{if((self=[super initWithStyle:UITableViewStyleInsetGrouped])){_desk=desk;_turn=desk.turn;}return self;}
- (void)viewDidLoad{
 [super viewDidLoad];TIOStyleResearchTable(self);
 for(NSString *kind in @[@"value",@"switch",@"unavailable",@"action",@"destructive"])[self.tableView registerClass:UITableViewCell.class forCellReuseIdentifier:kind];
 [self.tableView registerClass:TIOBoardOptionCell.class forCellReuseIdentifier:@"option"];
 [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(languageChanged) name:TIOUILanguageDidChangeNotification object:nil];
 [self words];_drawn=[self groups];
}
- (void)words{}
- (void)languageChanged{[self words];[self refresh];[self.tableView reloadData];}
- (NSArray<TIOBoardGroup *> *)groups{return @[];}
- (void)viewWillAppear:(BOOL)animated{[super viewWillAppear:animated];[self refresh];}
- (void)viewDidAppear:(BOOL)animated{
 [super viewDidAppear:animated];UINavigationController *nav=self.navigationController;
 if(self.gone&&nav.topViewController==self)[nav popViewControllerAnimated:YES];   /* a page under it that is gone too does the same */
}
- (BOOL)gone{return _turn!=_desk.turn;}
- (void)traitCollectionDidChange:(UITraitCollection *)previous{[super traitCollectionDidChange:previous];if(LargeText(previous)!=LargeText(self.traitCollection))[self refresh];}
/* Which rows there are and the words around them. */
static NSArray *Shape(NSArray<TIOBoardGroup *> *groups){
 NSMutableArray *all=[NSMutableArray new];
 for(TIOBoardGroup *g in groups){[all addObject:@[g.header?:@"",g.footer?:@""]];for(TIOBoardRow *r in g.rows)[all addObject:[@[r.kind,r.key] componentsJoinedByString:@" "]];}
 return all;
}
- (void)refresh{
 if(!self.isViewLoaded||self.gone)return;
 TIOKitReadRows(self.tableView);NSArray<TIOBoardGroup *> *was=_drawn;_drawn=[self groups];
 if(![Shape(was) isEqual:Shape(_drawn)]){_taller=NO;[self.tableView reloadData];return;}
 NSMutableArray<NSIndexPath *> *old=[NSMutableArray new];
 for(NSUInteger s=0;s<_drawn.count;s++)for(NSUInteger i=0;i<_drawn[s].rows.count;i++){
  TIOBoardRow *a=was[s].rows[i],*b=_drawn[s].rows[i];NSIndexPath *p=At((NSInteger)i,(NSInteger)s);if(b.cell)continue;
  /* A switch that the user has just turned shows its state already, and would lose its movement. */
  UISwitch *toggle=(UISwitch *)[self.tableView cellForRowAtIndexPath:p].accessoryView;
  BOOL turned=a.on!=b.on&&!([toggle isKindOfClass:UISwitch.class]&&toggle.on==(b.on!=0));
  if(turned||![a.shown isEqual:b.shown])[old addObject:p];
 }
 if(old.count)[UIView performWithoutAnimation:^{[self.tableView reconfigureRowsAtIndexPaths:old];}];
 if(_taller||old.count)[self measure];   /* also a longer value can take one more line */
}
- (void)measure{_taller=NO;if(self.tableView.window)[UIView performWithoutAnimation:^{[self.tableView performBatchUpdates:nil completion:nil];}];}
- (BOOL)edit:(BOOL(^)(TIOBoardLayout *))change{BOOL done=[_desk edit:_turn by:change];[self refresh];return done;}
- (void)ask:(TIOBoardAsk *)ask then:(void(^)(NSInteger))chosen{
 NSUInteger turn=_turn;__weak typeof(self) weak=self;void(^answer)(NSInteger)=^(NSInteger option){TIOBoardList *s=weak;if(s&&s.turn==turn&&[s.desk stands:turn])chosen(option);};
 if(!ask)answer(0);
 else if(ask.options.count==1)TIOConfirm(self,ask.title,ask.message,ask.options[0],ask.destructive,^{answer(0);});
 else TIOChoose(self,ask.title,ask.message,ask.options,-1,nil,answer);
}
- (void)choose:(NSString *)title footer:(NSString *)footer from:(NSArray<TIOKitChoice *> *)choices current:(NSInteger)current then:(BOOL(^)(TIOBoardLayout *,NSInteger))change{
 NSUInteger turn=_turn;__weak typeof(self) weak=self;TIOKitChoiceModel *model=[[TIOKitChoiceModel alloc]initWithChoices:choices current:current];
 [self.navigationController pushViewController:[[TIOKitChoiceController alloc]initWithTitle:title model:model footer:footer chose:^(NSInteger index){TIOBoardList *s=weak;if(s.turn==turn)[s edit:^BOOL(TIOBoardLayout *l){return change(l,index);}];}] animated:YES];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)t{return (NSInteger)_drawn.count;}
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s{return (NSInteger)_drawn[(NSUInteger)s].rows.count;}
- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s{return _drawn[(NSUInteger)s].header;}
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s{return _drawn[(NSUInteger)s].footer;}
- (TIOBoardRow *)rowAt:(NSIndexPath *)p{return _drawn[(NSUInteger)p.section].rows[(NSUInteger)p.row];}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p{
 TIOBoardRow *r=[self rowAt:p];UITableViewCell *c=r.cell?:[t dequeueReusableCellWithIdentifier:r.kind forIndexPath:p];
 if(r.fill)r.fill(c);
 if(r.actions)TIOKitRowSetActions(c,r.actions);
 c.accessibilityIdentifier=[@"board-" stringByAppendingString:r.key];return c;
}
- (BOOL)tableView:(UITableView *)t shouldHighlightRowAtIndexPath:(NSIndexPath *)p{return [self rowAt:p].tap!=nil;}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p{[t deselectRowAtIndexPath:p animated:YES];void(^tap)(void)=[self rowAt:p].tap;if(tap&&!self.gone)tap();}
@end

#pragma mark The picture in a page

/* The picture, the line under it that calls it an example, and what the page puts below. */
@interface TIOBoardPictureCell:UITableViewCell
- (instancetype)initWithDesk:(TIOBoardDesk *)desk below:(UIView *)below;
@property(nonatomic,readonly) TIOBoardLensView *lens;
- (BOOL)showPage:(int)pos scene:(unsigned)scene;   /* YES: the line has other words, and maybe another height */
@end
@implementation TIOBoardPictureCell{TIOBoardDesk *_desk;UILabel *_caption;}
- (instancetype)initWithDesk:(TIOBoardDesk *)desk below:(UIView *)below{
 if(!(self=[super initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil]))return nil;
 _desk=desk;self.selectionStyle=UITableViewCellSelectionStyleNone;
 _lens=[TIOBoardLensView new];_lens.now=desk.now;_lens.accessibilityIdentifier=@"board-lens";
 _caption=[UILabel new];_caption.numberOfLines=0;TIODesignStyleHeaderLabel(_caption);_caption.accessibilityIdentifier=@"board-caption";
 UIStackView *all=[[UIStackView alloc]initWithArrangedSubviews:below?@[_lens,_caption,below]:@[_lens,_caption]];all.axis=UILayoutConstraintAxisVertical;all.spacing=TIOSpace2;
 all.translatesAutoresizingMaskIntoConstraints=NO;[self.contentView addSubview:all];
 NSLayoutConstraint *bottom=[all.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-TIOSpace3];bottom.priority=UILayoutPriorityRequired-1;
 [NSLayoutConstraint activateConstraints:@[[all.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:TIOSpace3],bottom,
  [all.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:TIOSpace3],[all.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-TIOSpace3]]];
 return self;
}
- (BOOL)showPage:(int)pos scene:(unsigned)scene{
 [_lens showLayout:_desk.layout page:pos scene:scene];
 NSString *was=_caption.text,*line=TIOBoardCaption(pos,_lens.result.clocks>0);_caption.text=line;return ![line isEqual:was];
}
@end

#pragma mark Choosing a block for a cell

@interface TIOBoardPageList:TIOBoardList   /* a page about one of the side pages */
- (instancetype)initWithDesk:(TIOBoardDesk *)desk side:(int)side index:(int)index;
@property(nonatomic,readonly) int side,index;
/* NULL when it is gone. */
- (const TIOBoardPage *)page;
@property(nonatomic) BOOL deleted;
- (BOOL)editPage:(BOOL(^)(TIOBoardPage *page))change;
@end
static TIOBoardPage *PageIn(TIOBoardLayout *l,int side,int i){
 int n=side==TIO_SIDE_LEFT?l->nl:l->nr;return i<0||i>=n?NULL:&(side==TIO_SIDE_LEFT?l->left:l->right)[i];
}
@implementation TIOBoardPageList
- (instancetype)initWithDesk:(TIOBoardDesk *)desk side:(int)side index:(int)index{if((self=[super initWithDesk:desk])){_side=side;_index=index;}return self;}
- (const TIOBoardPage *)page{return self.turn==self.desk.turn&&!_deleted?PageIn((TIOBoardLayout *)self.desk.layout,_side,_index):NULL;}
- (BOOL)gone{return !self.page;}
- (BOOL)editPage:(BOOL(^)(TIOBoardPage *))change{
 int side=_side,i=_index;return [self edit:^BOOL(TIOBoardLayout *l){TIOBoardPage *p=PageIn(l,side,i);return p&&change(p);}];
}
@end

@interface TIOBoardChooser:TIOBoardPageList
@property(nonatomic) unsigned row,col;
@end
@implementation TIOBoardChooser
- (void)words{self.title=TIOText(@"board.choose");}
- (void)take:(BOOL(^)(TIOBoardPage *page))change{if([self editPage:change])[self.navigationController popViewControllerAnimated:YES];}
- (TIOBoardRow *)option:(unsigned)type arg:(unsigned)arg{
 const TIOBoardPage *p=self.page;unsigned row=_row,col=_col;int i=tio_board_block_at(p,row,col);TBBlock at;
 BOOL current=i>=0&&p->block[i].type==type&&(type==TB_BLK_CLOCK||p->block[i].arg==arg);
 /* A block over several cells is chosen anew from its first one. */
 BOOL room=current||tio_board_fit(p,i<0?row:p->block[i].row,i<0?col:p->block[i].col,i,type,arg,&at);
 __weak typeof(self) weak=self;
 return OptionRow([NSString stringWithFormat:@"block-%u-%u",type,arg],TIOBoardBlockName(type,arg),TIOBoardBlockDetail(type,arg),current,room?nil:TIOBoardNoRoom(p->grid,type),^{
  TIOBoardChooser *s=weak;if(current)[s.navigationController popViewControllerAnimated:YES];else [s take:^BOOL(TIOBoardPage *page){return tio_board_choose(page,row,col,type,arg);}];
 });
}
- (NSArray<TIOBoardGroup *> *)groups{
 const TIOBoardPage *p=self.page;if(!p)return @[];
 __weak typeof(self) weak=self;unsigned row=_row,col=_col;int i=tio_board_block_at(p,row,col);NSMutableArray *all=[NSMutableArray new];
 if(i>=0&&tio_board_is_info(p->block[i].type)){
  const TBBlock *b=&p->block[i];NSMutableArray *rows=[NSMutableArray arrayWithObject:ValueRow(@"size",TIOText(@"board.clock.size"),TIOBoardSizeName(b->rows,b->cols),nil,^{[weak chooseSize];})];
  if(b->type==TB_BLK_CLOCK)[rows addObject:ValueRow(@"clockStyle",TIOText(@"board.block.clockStyle"),TIOBoardStyleName(b->arg),tio_board_block_clock_ok(p,i,tb_clock_block_style(b->arg,self.desk.layout->clock[0]))?nil:TIOText(@"board.block.larger"),^{[weak chooseStyle];})];
  [all addObject:Group(nil,rows,nil)];
 }
 [all addObject:Group(nil,@[OptionRow(@"block-empty",TIOText(@"board.empty"),nil,i<0,nil,^{
  TIOBoardChooser *s=weak;if(i<0)[s.navigationController popViewControllerAnimated:YES];else [s take:^BOOL(TIOBoardPage *page){return tio_board_block_remove(page,tio_board_block_at(page,row,col));}];
 })],nil)];
 NSMutableArray *apps=[NSMutableArray new],*info=[NSMutableArray new];
 for(unsigned app=TB_APP_RECORDER;app<=TB_APP_LIST;app++)[apps addObject:[self option:TB_BLK_SHORTCUT arg:app]];
 for(unsigned k=0;k<TIO_BOARD_INFO_KINDS;k++)[info addObject:[self option:tio_board_info_kinds[k] arg:0]];
 [all addObject:Group(TIOText(@"board.choose.apps"),apps,nil)];
 [all addObject:Group(TIOText(@"board.choose.actions"),@[[self option:TB_BLK_ACTION arg:TB_ACTION_DOWN],[self option:TB_BLK_ACTION arg:TB_ACTION_UP]],nil)];
 [all addObject:Group(TIOText(@"board.choose.info"),info,nil)];
 return all;
}
- (void)chooseSize{
 const TIOBoardPage *p=self.page;if(!p)return;
 unsigned row=_row,col=_col;int i=tio_board_block_at(p,row,col);TBBlock size[TB_REC_BLOCKS_MAX];unsigned n=tio_board_sizes(p,i,size);
 NSMutableArray *choices=[NSMutableArray new];NSMutableData *all=[NSMutableData dataWithBytes:size length:n*sizeof *size];NSInteger current=-1;
 for(unsigned k=0;k<n;k++){
  [choices addObject:[TIOKitChoice choiceWithTitle:TIOBoardSizeName(size[k].rows,size[k].cols) detail:TIOBoardSizeDetail(size[k].rows,size[k].cols)]];
  if(size[k].rows==p->block[i].rows&&size[k].cols==p->block[i].cols)current=(NSInteger)k;
 }
 int side=self.side,index=self.index;__weak typeof(self) weak=self;
 [self choose:TIOText(@"board.clock.size") footer:nil from:choices current:current then:^BOOL(TIOBoardLayout *l,NSInteger k){
  TIOBoardPage *page=PageIn(l,side,index);const TBBlock *b=(const TBBlock *)all.bytes+k;int at=page?tio_board_block_at(page,row,col):-1;
  if(at<0||!tio_board_resize(page,at,b->rows,b->cols))return NO;
  /* A larger block may begin above or left of the cell that was tapped, and stays there when it is made smaller: this page goes with it. */
  TIOBoardChooser *s=weak;s.row=page->block[at].row;s.col=page->block[at].col;return YES;
 }];
}
- (void)chooseStyle{
 const TIOBoardPage *p=self.page;if(!p)return;
 unsigned row=_row,col=_col;int i=tio_board_block_at(p,row,col),side=self.side,index=self.index;NSMutableArray *choices=[NSMutableArray new];
 for(unsigned style=TB_STYLE_MAIN;style<=TB_STYLE_ANALOGUE;style++)
  [choices addObject:tio_board_block_clock_ok(p,i,style)?[TIOKitChoice choiceWithTitle:TIOBoardStyleName(style) detail:nil]:[TIOKitChoice unavailableChoiceWithTitle:TIOBoardStyleName(style) reason:TIOText(@"board.block.larger")]];
 [self choose:TIOText(@"board.block.clockStyle") footer:nil from:choices current:p->block[i].arg then:^BOOL(TIOBoardLayout *l,NSInteger style){
  TIOBoardPage *page=PageIn(l,side,index);return page&&tio_board_block_clock_set(page,tio_board_block_at(page,row,col),(unsigned)style);
 }];
}
@end

#pragma mark The cells of a side page

/* One button for each block and each empty cell, where the glasses have them. */
@interface TIOBoardCanvas:UIView
@property(nonatomic,copy) void(^open)(unsigned row,unsigned col);
- (BOOL)showPage:(const TIOBoardPage *)page;   /* YES: it has another height now */
@end
@interface TIOBoardCanvasCell:UIControl
@property(nonatomic) TBBlock place;
/* The name in this font. Where one of its words would not fit in a cell of this width and break: the shorter name, and that smaller if it has to be. */
- (void)fit:(CGFloat)width font:(UIFont *)font;
@end
@implementation TIOBoardCanvasCell{UILabel *_name;}
- (instancetype)initWithPage:(const TIOBoardPage *)page place:(TBBlock)place block:(BOOL)filled{
 if(!(self=[super initWithFrame:CGRectZero]))return nil;
 _place=place;self.backgroundColor=TIODesignColor(TIODesignColorBgSunken);self.layer.cornerRadius=TIORadiusSM;self.layer.cornerCurve=kCACornerCurveContinuous;
 UIView *inside;
 if(filled){
  _name=[UILabel new];_name.text=TIOBoardBlockName(place.type,place.arg);_name.textColor=TIODesignColor(TIODesignColorLabel);_name.textAlignment=NSTextAlignmentCenter;_name.numberOfLines=3;inside=_name;
 }else{
  UIImageView *plus=[[UIImageView alloc]initWithImage:[UIImage systemImageNamed:@"plus" withConfiguration:[UIImageSymbolConfiguration configurationWithTextStyle:UIFontTextStyleFootnote]]];
  plus.tintColor=TIODesignColor(TIODesignColorLabelSecondary);plus.contentMode=UIViewContentModeCenter;inside=plus;
 }
 inside.translatesAutoresizingMaskIntoConstraints=NO;[self addSubview:inside];
 [NSLayoutConstraint activateConstraints:@[[inside.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],[inside.topAnchor constraintGreaterThanOrEqualToAnchor:self.topAnchor constant:TIOSpace1],
  [inside.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:TIOSpace1],[inside.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-TIOSpace1]]];
 self.isAccessibilityElement=YES;self.accessibilityTraits=UIAccessibilityTraitButton;self.accessibilityLabel=TIOBoardCellSpoken(page,place.row,place.col);
 self.accessibilityIdentifier=[NSString stringWithFormat:@"board-cell-%u-%u",place.row,place.col];
 return self;
}
static BOOL Whole(NSString *name,UIFont *font,CGFloat room){
 for(NSString *word in [name componentsSeparatedByString:@" "])if([word sizeWithAttributes:@{NSFontAttributeName:font}].width>room)return NO;
 return YES;
}
- (void)fit:(CGFloat)width font:(UIFont *)font{
 CGFloat room=floor(width-2*TIOSpace1),size=font.pointSize;if(!_name||room<=0)return;
 NSString *name=TIOBoardBlockName(_place.type,_place.arg);if(!Whole(name,font,room))name=TIOBoardBlockShort(_place.type,_place.arg);
 while(size>1&&!Whole(name,font,room)){size-=.5;font=[font fontWithSize:size];}
 if(![_name.text isEqual:name])_name.text=name;
 if(![_name.font isEqual:font])_name.font=font;
}
- (void)setHighlighted:(BOOL)highlighted{[super setHighlighted:highlighted];self.backgroundColor=TIODesignColor(highlighted?TIODesignColorAccentSoft:TIODesignColorBgSunken);}
@end
@implementation TIOBoardCanvas{TIOBoardPage _page;TBGridDef _grid;NSArray<TIOBoardCanvasCell *> *_cells;NSString *_language;}
/* Three lines of a name fit in a cell, and a finger. */
- (CGFloat)rowHeight{return MAX(TIOHitMin,ceil(TIODesignFontForTraits(TIODesignTextStyleFootnote,self.traitCollection).lineHeight*(_grid.cols>2?3:2))+2*TIOSpace1);}
- (CGSize)intrinsicContentSize{return CGSizeMake(UIViewNoIntrinsicMetric,_grid.rows*(self.rowHeight+TIOSpace2)-TIOSpace2);}
- (void)traitCollectionDidChange:(UITraitCollection *)previous{[super traitCollectionDidChange:previous];[self invalidateIntrinsicContentSize];[self setNeedsLayout];}
- (BOOL)showPage:(const TIOBoardPage *)page{
 if(_cells&&!memcmp(page,&_page,sizeof _page)&&[_language isEqual:TIOUILanguage()])return NO;
 CGFloat was=_cells?self.intrinsicContentSize.height:0;_page=*page;_language=TIOUILanguage();(void)tb_grid_def(page->grid,&_grid);
 for(UIView *v in _cells)[v removeFromSuperview];
 NSMutableArray *cells=[NSMutableArray new];__weak typeof(self) weak=self;
 for(unsigned r=0;r<_grid.rows;r++)for(unsigned c=0;c<_grid.cols;c++){
  int i=tio_board_block_at(page,r,c);if(i>=0&&(page->block[i].row!=r||page->block[i].col!=c))continue;
  TBBlock place=i>=0?page->block[i]:(TBBlock){.row=(uint8_t)r,.col=(uint8_t)c,.rows=1,.cols=1};
  TIOBoardCanvasCell *cell=[[TIOBoardCanvasCell alloc]initWithPage:page place:place block:i>=0];
  [cell addAction:[UIAction actionWithHandler:^(UIAction *a){(void)a;TIOBoardCanvas *s=weak;if(s.open)s.open(r,c);}] forControlEvents:UIControlEventTouchUpInside];
  [self addSubview:cell];[cells addObject:cell];
 }
 _cells=cells;self.accessibilityElements=cells;   /* row by row */
 [self invalidateIntrinsicContentSize];[self setNeedsLayout];return was!=self.intrinsicContentSize.height;
}
- (void)layoutSubviews{
 [super layoutSubviews];if(!_grid.cols)return;
 CGFloat w=(self.bounds.size.width+TIOSpace2)/_grid.cols,h=(self.bounds.size.height+TIOSpace2)/_grid.rows;UIFont *font=TIODesignFontForTraits(TIODesignTextStyleFootnote,self.traitCollection);
 /* The fill alone hardly shows in dark: a hairline goes around each cell, in the colour of this appearance. */
 CGColorRef line=[TIODesignColor(TIODesignColorSeparator) resolvedColorWithTraitCollection:self.traitCollection].CGColor;
 for(TIOBoardCanvasCell *c in _cells){c.layer.borderWidth=1;c.layer.borderColor=line;c.frame=CGRectMake(c.place.col*w,c.place.row*h,c.place.cols*w-TIOSpace2,c.place.rows*h-TIOSpace2);[c fit:c.frame.size.width font:font];}
}
@end

#pragma mark A side page

@interface TIOBoardSideEditor:TIOBoardPageList
@end
@implementation TIOBoardSideEditor{TIOBoardPictureCell *_picture;UITableViewCell *_cells;TIOBoardCanvas *_canvas;}
- (int)position{return TIOBoardPagePosition(self.side,self.index,self.desk.layout->nl);}
- (void)words{self.title=TIOBoardPageName(self.position);}
- (void)viewDidLoad{
 __weak typeof(self) weak=self;
 _picture=[[TIOBoardPictureCell alloc]initWithDesk:self.desk below:nil];
 _canvas=[TIOBoardCanvas new];_canvas.open=^(unsigned row,unsigned col){[weak openRow:row col:col];};
 _cells=[[UITableViewCell alloc]initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];_cells.selectionStyle=UITableViewCellSelectionStyleNone;
 _canvas.translatesAutoresizingMaskIntoConstraints=NO;[_cells.contentView addSubview:_canvas];
 NSLayoutConstraint *bottom=[_canvas.bottomAnchor constraintEqualToAnchor:_cells.contentView.bottomAnchor constant:-TIOSpace3];bottom.priority=UILayoutPriorityRequired-1;
 [NSLayoutConstraint activateConstraints:@[[_canvas.topAnchor constraintEqualToAnchor:_cells.contentView.topAnchor constant:TIOSpace3],bottom,
  [_canvas.leadingAnchor constraintEqualToAnchor:_cells.contentView.leadingAnchor constant:TIOSpace3],[_canvas.trailingAnchor constraintEqualToAnchor:_cells.contentView.trailingAnchor constant:-TIOSpace3]]];
 [super viewDidLoad];
}
- (void)openRow:(unsigned)row col:(unsigned)col{
 if(self.gone)return;
 TIOBoardChooser *c=[[TIOBoardChooser alloc]initWithDesk:self.desk side:self.side index:self.index];c.turn=self.turn;c.row=row;c.col=col;[self.navigationController pushViewController:c animated:YES];
}
- (NSArray<TIOBoardGroup *> *)groups{
 const TIOBoardPage *p=self.page;if(!p)return @[];
 __weak typeof(self) weak=self;if([_picture showPage:self.position scene:TIO_BOARD_LENS_IDLE])self.taller=YES;
 NSString *name=TIOText(@"board.name");
 TIOBoardRow *named=TIOBoardGridNamed(p->grid)?ValueRow(@"name",name,TIOBoardTitleName(p->title),nil,^{[weak chooseName];}):UnavailableRow(@"name",name,TIOText(@"board.name.hidden"));
 NSMutableArray *cells=[NSMutableArray new];
 if(!LargeText(self.traitCollection)){if([_canvas showPage:p])self.taller=YES;[cells addObject:OwnRow(@"grid",_cells)];}
 else{   /* no room for names in a grid: the same cells one under the other */
  TBGridDef g={0};(void)tb_grid_def(p->grid,&g);
  for(unsigned r=0;r<g.rows;r++)for(unsigned c=0;c<g.cols;c++){
   int i=tio_board_block_at(p,r,c);const TBBlock *b=i<0?NULL:&p->block[i];if(b&&(b->row!=r||b->col!=c))continue;
   [cells addObject:ValueRow([NSString stringWithFormat:@"cell-%u-%u",r,c],TIOBoardCellName(r,c,b?b->rows:1,b?b->cols:1),b?TIOBoardBlockName(b->type,b->arg):TIOText(@"board.empty"),nil,^{[weak openRow:r col:c];})];
  }
 }
 return @[Group(nil,@[OwnRow(@"preview",_picture)],nil),
  Group(nil,@[ValueRow(@"gridSize",TIOText(@"board.grid"),TIOBoardGridName(p->grid),nil,^{[weak chooseGrid];}),named],nil),
  Group(TIOText(@"board.page.content"),cells,nil),
  Group(nil,@[DestructiveRow(@"delete",TIOText(@"board.delete.this"),^{[weak delete];})],nil)];
}
- (void)chooseName{
 const TIOBoardPage *p=self.page;if(!p)return;
 NSMutableArray *choices=[NSMutableArray new];int side=self.side,i=self.index;
 for(unsigned title=TB_TITLE_NONE;title<TB_TITLES;title++)[choices addObject:[TIOKitChoice choiceWithTitle:TIOBoardTitleName(title) detail:nil]];
 [self choose:TIOText(@"board.name") footer:nil from:choices current:p->title then:^BOOL(TIOBoardLayout *l,NSInteger title){
  TIOBoardPage *page=PageIn(l,side,i);if(!page)return NO;
  page->title=(uint8_t)title;return YES;
 }];
}
/* A grid that some blocks don't fit in asks first, with their number; a list goes with them where its rows would not all be seen. */
- (void)chooseGrid{
 const TIOBoardPage *p=self.page;if(!p)return;
 NSMutableArray *choices=[NSMutableArray new];__weak typeof(self) weak=self;
 for(unsigned grid=0;grid<TB_GRID_COUNT;grid++)[choices addObject:[TIOKitChoice choiceWithTitle:TIOBoardGridName(grid) detail:TIOBoardGridDetail(grid)]];
 TIOKitChoiceModel *model=[[TIOKitChoiceModel alloc]initWithChoices:choices current:p->grid];
 [self.navigationController pushViewController:[[TIOKitChoiceController alloc]initWithTitle:TIOText(@"board.grid") model:model footer:nil chose:^(NSInteger grid){[weak takeGrid:(unsigned)grid];}] animated:YES];
}
- (void)takeGrid:(unsigned)grid{
 if(![self.desk stands:self.turn]||!self.page)return;
 TIOBoardPage to;unsigned gone=tio_board_regrid(self.page,grid,&to);__weak typeof(self) weak=self;
 [self ask:TIOBoardAskGrid(grid,gone) then:^(NSInteger yes){(void)yes;[weak editPage:^BOOL(TIOBoardPage *page){TIOBoardPage next;(void)tio_board_regrid(page,grid,&next);*page=next;return YES;}];}];
}
- (void)delete{
 const TIOBoardPage *p=self.page;if(!p)return;
 int side=self.side,i=self.index;__weak typeof(self) weak=self;
 [self ask:TIOBoardAskDelete(self.position,p->n) then:^(NSInteger yes){
  (void)yes;TIOBoardSideEditor *s=weak;   /* not through edit:, which would show the next page in this one's place */
  if([s.desk edit:s.turn by:^BOOL(TIOBoardLayout *l){return tio_board_page_remove(l,side,i);}]){s.deleted=YES;[s.navigationController popViewControllerAnimated:YES];}
 }];
}
@end

#pragma mark Main

@interface TIOBoardMainEditor:TIOBoardList
@end
@implementation TIOBoardMainEditor{TIOBoardPictureCell *_picture;UISegmentedControl *_scene;BOOL _resized;}
static NSString *const SceneKeys[]={@"board.example.idle",@"board.example.busy",@"board.example.route"};
- (void)words{
 self.title=TIOText(@"board.main");
 for(NSUInteger i=0;i<3;i++)[_scene setTitle:TIOText(SceneKeys[i]) forSegmentAtIndex:i];
}
- (void)viewDidLoad{
 _scene=[[UISegmentedControl alloc]initWithItems:@[TIOText(SceneKeys[0]),TIOText(SceneKeys[1]),TIOText(SceneKeys[2])]];
 _scene.selectedSegmentIndex=TIO_BOARD_LENS_IDLE;_scene.accessibilityIdentifier=@"board-example";[_scene addTarget:self action:@selector(refresh) forControlEvents:UIControlEventValueChanged];
 _picture=[[TIOBoardPictureCell alloc]initWithDesk:self.desk below:TIODesignSegmentedChoice(_scene,TIOText(@"board.example"))];
 __weak typeof(self) weak=self;_picture.lens.drew=^{[weak refresh];};
 [super viewDidLoad];
}
- (NSArray<TIOBoardGroup *> *)groups{
 if(self.gone)return @[];
 const TIOBoardLayout *l=self.desk.layout;__weak typeof(self) weak=self;
 if([_picture showPage:0 scene:(unsigned)MAX(_scene.selectedSegmentIndex,0)])self.taller=YES;
 TIOBoardLensResult drawn=_picture.lens.result;unsigned without=TIOBoardItemsWithoutRoom(drawn.shown,drawn.wanted);
 NSMutableArray *clock=[NSMutableArray arrayWithObject:SwitchRow(@"clock",TIOText(@"board.clock.show"),nil,tio_board_clock_shown(l),^(BOOL on){[weak edit:^BOOL(TIOBoardLayout *to){tio_board_set_clock_shown(to,on);return YES;}];})];
 if(tio_board_clock_shown(l)){
  BOOL top=l->clock[2]==TB_POS_TOP;NSString *style=TIOText(@"board.clock.style"),*size=TIOText(@"board.clock.size"),*fixed=TIOText(@"board.clock.top");
  [clock addObject:top?UnavailableRow(@"style",style,fixed):ValueRow(@"style",style,TIOBoardStyleName(l->clock[0]),nil,^{[weak chooseStyle];})];
  [clock addObject:top?UnavailableRow(@"size",size,fixed):ValueRow(@"size",size,TIOBoardClockSizeName(tio_board_clock_size(l)),_resized?TIOText(@"board.clock.resized"):nil,^{[weak chooseSize];})];
  [clock addObject:ValueRow(@"position",TIOText(@"board.clock.position"),TIOBoardPositionName(l->clock[2]),nil,^{[weak choosePosition];})];
 }
 /* Also without a clock on Main: the clocks on the side pages follow it. */
 [clock addObject:SwitchRow(@"24h",TIOText(@"board.clock.24h"),TIOText(@"board.clock.24h.detail"),tio_board_clock_24h(l),^(BOOL on){[weak edit:^BOOL(TIOBoardLayout *to){tio_board_set_clock_24h(to,on);return YES;}];})];
 static const unsigned items[]={TB_ITEM_DATE,TB_ITEM_BATTERY,TB_ITEM_EVENT,TB_ITEM_TODO,TB_ITEM_TURN,TB_ITEM_TIMER,TB_ITEM_PLAY,TB_ITEM_REC,TB_ITEM_WEATHER};
 BOOL noSong=self.desk.song&&self.desk.song()==TIOBoardSongNo;
 NSMutableArray *rows=[NSMutableArray new];NSString *noRoom=TIOText(@"board.example.noRoom");
 for(unsigned i=0;i<sizeof items/sizeof *items;i++){
  unsigned item=items[i];NSString *detail=without&item?noRoom:item==TB_ITEM_BATTERY?TIOText(@"board.item.battery.detail"):nil;
  /* Glasses that can't show the song: it can't be turned on for them, but a layout that has it keeps it until it is turned off. */
  if(item==TB_ITEM_PLAY&&noSong){
   detail=TIOText(@"kit.unavailable.firmware");
   if(!tio_board_item(l,item)){[rows addObject:UnavailableRow([NSString stringWithFormat:@"item-%u",item],TIOBoardItemName(item),detail)];continue;}
  }
  [rows addObject:SwitchRow([NSString stringWithFormat:@"item-%u",item],TIOBoardItemName(item),detail,tio_board_item(l,item),^(BOOL on){[weak edit:^BOOL(TIOBoardLayout *to){tio_board_set_item(to,item,on);return YES;}];})];
 }
 [rows addObject:ValueRow(@"countdown",TIOText(@"board.countdown"),TIOBoardCountdownName(tio_board_countdown(l)),without&TB_ITEM_SOON?noRoom:nil,^{[weak chooseCountdown];})];
 return @[Group(nil,@[OwnRow(@"preview",_picture)],nil),Group(TIOText(@"board.clock"),clock,nil),Group(TIOText(@"board.items"),rows,nil)];
}
- (void)chooseStyle{
 static const uint8_t styles[]={TB_STYLE_PIXEL,TB_STYLE_SOLID,TB_STYLE_THIN,TB_STYLE_HOLLOW,TB_STYLE_SEGMENT,TB_STYLE_DOTS,TB_STYLE_ANALOGUE};
 NSMutableArray *choices=[NSMutableArray new];NSInteger current=-1;__weak typeof(self) weak=self;
 for(unsigned i=0;i<sizeof styles;i++){[choices addObject:[TIOKitChoice choiceWithTitle:TIOBoardStyleName(styles[i]) detail:nil]];if(styles[i]==self.desk.layout->clock[0])current=(NSInteger)i;}
 [self choose:TIOText(@"board.clock.style") footer:nil from:choices current:current then:^BOOL(TIOBoardLayout *l,NSInteger i){bool resized;BOOL ok=tio_board_set_clock_style(l,styles[i],&resized);[weak resized:ok&&resized];return ok;}];
}
- (void)choosePosition{
 NSMutableArray *choices=[NSMutableArray new];__weak typeof(self) weak=self;
 for(unsigned pos=0;pos<=TB_POS_TOP;pos++)[choices addObject:[TIOKitChoice choiceWithTitle:TIOBoardPositionName(pos) detail:nil]];
 [self choose:TIOText(@"board.clock.position") footer:nil from:choices current:self.desk.layout->clock[2] then:^BOOL(TIOBoardLayout *l,NSInteger pos){bool resized;BOOL ok=tio_board_set_clock_position(l,(unsigned)pos,&resized);[weak resized:ok&&resized];return ok;}];
}
- (void)resized:(BOOL)resized{_resized=resized;}
- (void)chooseSize{
 const TIOBoardLayout *l=self.desk.layout;NSMutableArray *choices=[NSMutableArray new];__weak typeof(self) weak=self;
 for(unsigned size=TB_SIZE_M;size<=TB_SIZE_XL;size++){
  NSString *no=TIOBoardClockReason(tio_board_clock_fit(l->clock[0],size,l->clock[2])),*name=TIOBoardClockSizeName(size);
  [choices addObject:no?[TIOKitChoice unavailableChoiceWithTitle:name reason:no]:[TIOKitChoice choiceWithTitle:name detail:nil]];
 }
 [self choose:TIOText(@"board.clock.size") footer:nil from:choices current:(NSInteger)tio_board_clock_size(l)-TB_SIZE_M then:^BOOL(TIOBoardLayout *to,NSInteger i){[weak resized:NO];return tio_board_set_clock_size(to,TB_SIZE_M+(unsigned)i);}];
}
- (void)chooseCountdown{
 static const uint8_t minutes[]={0,5,15,30};NSMutableArray *choices=[NSMutableArray new];NSInteger current=-1;
 for(unsigned i=0;i<sizeof minutes;i++){[choices addObject:[TIOKitChoice choiceWithTitle:TIOBoardCountdownName(minutes[i]) detail:nil]];if(minutes[i]==tio_board_countdown(self.desk.layout))current=(NSInteger)i;}
 [self choose:TIOText(@"board.countdown") footer:nil from:choices current:current then:^BOOL(TIOBoardLayout *l,NSInteger i){return tio_board_set_countdown(l,minutes[i]);}];
}
@end

#pragma mark The line and the button at the bottom

/* What the glasses have or do with the layout, and the one thing to do about it. The words and the button come from TIOBoardBar. */
@interface TIOBoardBarView:UIView
@property(nonatomic,copy) void(^pressed)(TIOBoardDo action);
@property(nonatomic,readonly) TIOBoardBarLook *look;
- (BOOL)show:(TIOBoardBarLook *)look;   /* YES: the line has other words, and maybe another height */
@end
@implementation TIOBoardBarView{UIView *_status;UIImageView *_icon;UIActivityIndicatorView *_spinner;UILabel *_line;UIButton *_button;}
- (instancetype)initWithFrame:(CGRect)frame{
 if(!(self=[super initWithFrame:frame]))return nil;
 _icon=[UIImageView new];_icon.preferredSymbolConfiguration=[UIImageSymbolConfiguration configurationWithTextStyle:UIFontTextStyleFootnote];_icon.contentMode=UIViewContentModeCenter;
 _spinner=[[UIActivityIndicatorView alloc]initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];_spinner.color=TIODesignColor(TIODesignColorLabelSecondary);
 for(UIView *v in @[_icon,_spinner]){[v setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];[v setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];}
 _line=[UILabel new];_line.font=TIODesignFont(TIODesignTextStyleFootnote);_line.adjustsFontForContentSizeCategory=YES;_line.numberOfLines=0;_line.textColor=TIODesignColor(TIODesignColorLabel);
 UIStackView *words=[[UIStackView alloc]initWithArrangedSubviews:@[_icon,_spinner,_line]];words.spacing=TIOSpace2;words.alignment=UIStackViewAlignmentCenter;words.translatesAutoresizingMaskIntoConstraints=NO;
 _status=[UIView new];[_status addSubview:words];_status.isAccessibilityElement=YES;_status.accessibilityIdentifier=@"board-status";
 [NSLayoutConstraint activateConstraints:@[[words.topAnchor constraintEqualToAnchor:_status.topAnchor],[words.bottomAnchor constraintEqualToAnchor:_status.bottomAnchor],
  [words.centerXAnchor constraintEqualToAnchor:_status.centerXAnchor],[words.leadingAnchor constraintGreaterThanOrEqualToAnchor:_status.leadingAnchor]]];
 _button=[UIButton buttonWithType:UIButtonTypeSystem];_button.accessibilityIdentifier=@"board-send";[_button addTarget:self action:@selector(press) forControlEvents:UIControlEventTouchUpInside];
 UIStackView *all=[[UIStackView alloc]initWithArrangedSubviews:@[_status,_button]];all.axis=UILayoutConstraintAxisVertical;all.spacing=TIOSpace2;all.translatesAutoresizingMaskIntoConstraints=NO;[self addSubview:all];
 [NSLayoutConstraint activateConstraints:@[[all.topAnchor constraintEqualToAnchor:self.topAnchor],[all.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],[all.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],[all.trailingAnchor constraintEqualToAnchor:self.trailingAnchor]]];
 return self;
}
- (void)press{if(_look.enabled&&_pressed)_pressed(_look.action);}
- (BOOL)show:(TIOBoardBarLook *)look{
 TIOBoardBarLook *was=_look;_look=look;
 _icon.hidden=!look.symbol;_icon.image=look.symbol?[UIImage systemImageNamed:look.symbol]:nil;_spinner.hidden=look.symbol!=nil;if(look.symbol)[_spinner stopAnimating];else [_spinner startAnimating];
 _icon.tintColor=TIODesignColor(look.tone==TIOBoardToneGood?TIODesignColorStatusOk:look.tone==TIOBoardToneWarn?TIODesignColorStatusWarn:look.tone==TIOBoardToneBad?TIODesignColorStatusDanger:TIODesignColorLabelSecondary);
 _line.text=look.line;_status.accessibilityLabel=look.line;
 if(![was.button isEqual:look.button]||was.primary!=look.primary)[UIView performWithoutAnimation:^{
  self->_button.configuration=nil;[self->_button setTitle:look.button forState:UIControlStateNormal];TIODesignStyleButton(self->_button,look.primary?TIODesignButtonPrimary:TIODesignButtonSecondary);
  self->_button.accessibilityLabel=look.button;[self->_button layoutIfNeeded];
 }];
 _button.enabled=look.enabled;return ![was.line isEqual:look.line];
}
@end

#pragma mark The first page

@interface TIOBoardTable:TIOBoardList
@property(nonatomic) int shown;                                    /* the page in the picture, counted from Main */
@property(nonatomic,copy) TIOBoardWidgetsState(^widgets)(void),(^todos)(void);    /* whether the glasses pass events on, and to-dos; nil: not known */
@property(nonatomic,copy) TIOBoardBarState(^state)(void);          /* of the glasses and the link */
@property(nonatomic,strong) UITableViewCell *bar;                  /* the line and the button when they stand among the rows; nil: they are below the list */
@property(nonatomic,copy) BOOL(^twoLayouts)(void);                 /* the glasses hold another layout than the last known one, and which to keep is not answered */
@property(nonatomic,copy) void(^reset)(void),(^drew)(void);
@property(nonatomic) BOOL locked;                                  /* no taps and no edits: what is shown is on its way to the glasses */
@property(nonatomic,readonly) NSInteger pagesGroup;
@end
@implementation TIOBoardTable{TIOBoardPictureCell *_picture;UIPageControl *_pager;}
- (void)viewDidLoad{
 _pager=[UIPageControl new];_pager.hidesForSinglePage=YES;_pager.accessibilityElementsHidden=YES;_pager.accessibilityIdentifier=@"board-pager";   /* VoiceOver steps in the picture */
 _pager.pageIndicatorTintColor=TIODesignColor(TIODesignColorLabelTertiary);_pager.currentPageIndicatorTintColor=TIODesignColor(TIODesignColorAccent);
 [_pager addTarget:self action:@selector(paged) forControlEvents:UIControlEventValueChanged];
 _picture=[[TIOBoardPictureCell alloc]initWithDesk:self.desk below:_pager];
 __weak typeof(self) weak=self;_picture.lens.step=^(int by){[weak turnTo:weak.shown+by];};
 [super viewDidLoad];
}
- (void)viewDidAppear:(BOOL)animated{
 [super viewDidAppear:animated];
 /* A swipe to the right on the picture turns to the page on the left and does not leave this one. */
 if(@available(iOS 26.0,macCatalyst 26.0,*))for(UIGestureRecognizer *g in _picture.lens.gestureRecognizers)[self.navigationController.interactiveContentPopGestureRecognizer requireGestureRecognizerToFail:g];
}
- (void)paged{[self turnTo:(int)_pager.currentPage-self.desk.layout->nl];}
- (void)turnTo:(int)pos{[self show:pos];if(self.taller)[self measure];}
- (void)show:(int)pos{
 const TIOBoardLayout *l=self.desk.layout;_shown=MAX(-l->nl,MIN(l->nr,pos));
 if([_picture showPage:_shown scene:TIO_BOARD_LENS_IDLE])self.taller=YES;
 _pager.numberOfPages=l->nl+1+l->nr;_pager.currentPage=l->nl+_shown;
}
/* The place of a row among the pages in the layout; NO for Main. */
- (BOOL)side:(int *)side index:(int *)i ofRow:(NSInteger)row{
 int nl=self.desk.layout->nl;*side=row<nl?TIO_SIDE_LEFT:TIO_SIDE_RIGHT;*i=(int)(row<nl?row:row-nl-1);return row!=nl;
}
- (NSInteger)pagesGroup{return _bar?2:1;}
- (NSInteger)pages{return self.desk.layout->nl+1+self.desk.layout->nr;}
/* The row of the part that the glasses refused says so. */
static BOOL Refused(const TIOBoardBarState *s,BOOL main,int side,int i){
 if(s->outcome!=TIOBoardOutcomeRefused)return NO;   /* once something was changed, place names no page any more */
 unsigned at=s->place.at;return main?at==TIO_AT_CLOCK||at==TIO_AT_ITEMS||at==TIO_AT_MAIN_BLOCKS||at==TIO_AT_MAIN_PAGE:at==(side==TIO_SIDE_LEFT?TIO_AT_LEFT:TIO_AT_RIGHT)&&s->place.page==i;
}
- (TIOBoardRow *)pageRow:(NSInteger)row state:(const TIOBoardBarState *)state{
 const TIOBoardLayout *l=self.desk.layout;__weak typeof(self) weak=self;int side,i;
 if(![self side:&side index:&i ofRow:row]){
  NSString *name=TIOBoardPageName(0),*value=TIOBoardMainValue(l);
  return l->main_mode?UnavailableRow(@"page-main",name,value):ValueRow(@"page-main",name,value,Refused(state,YES,0,0)?TIOText(@"board.page.refused"):nil,^{[weak openMain];});
 }
 const TIOBoardPage *p=PageIn((TIOBoardLayout *)l,side,i);int pos=TIOBoardPagePosition(side,i,l->nl);
 TIOBoardRow *r=ValueRow([NSString stringWithFormat:@"page-%@-%d",pos<0?@"left":@"right",abs(pos)],TIOBoardPageName(pos),TIOBoardPageTitle(p),Refused(state,NO,side,i)?TIOText(@"board.page.refused"):TIOBoardPageDetail(p),^{[weak openSide:side index:i];});
 NSMutableArray *actions=[NSMutableArray new];
 for(int by=-1;by<2;by+=2){
  TIOBoardLayout trial=*l;int s=side,k=i;if(!tio_board_page_step(&trial,&s,&k,by))continue;
  [actions addObject:[[UIAccessibilityCustomAction alloc]initWithName:TIOText(by<0?@"board.move.left":@"board.move.right") actionHandler:^BOOL(UIAccessibilityCustomAction *a){(void)a;return [weak move:side index:i by:by];}]];
 }
 [actions addObject:[[UIAccessibilityCustomAction alloc]initWithName:TIOText(@"board.delete") actionHandler:^BOOL(UIAccessibilityCustomAction *a){(void)a;TIOBoardTable *s=weak;if(!s||s.locked)return NO;[s delete:side index:i];return YES;}]];
 r.actions=actions;r.shown=[r.shown arrayByAddingObject:[actions valueForKey:@"name"]];return r;
}
- (NSString *)note{
 const TIOBoardLayout *l=self.desk.layout;
 BOOL events=tio_board_uses_schedule(l)&&_widgets&&_widgets()==TIOBoardWidgetsAbsent,todos=tio_board_uses_todos(l)&&_todos&&_todos()==TIOBoardWidgetsAbsent;
 if(events&&todos)return [@[TIOText(@"board.schedule"),TIOText(@"board.todos")] componentsJoinedByString:@"\n"];
 if(events||todos)return TIOText(events?@"board.schedule":@"board.todos");
 return tio_board_has_kept_parts(l)?TIOText(@"board.kept"):nil;
}
- (NSArray<TIOBoardGroup *> *)groups{
 const TIOBoardLayout *l=self.desk.layout;__weak typeof(self) weak=self;[self show:_shown];TIOBoardBarState state={0};if(_state)state=_state();
 NSMutableArray *pages=[NSMutableArray new],*controls=[NSMutableArray new];for(NSInteger i=0;i<self.pages;i++)[pages addObject:[self pageRow:i state:&state]];
 BOOL full=l->nl>=(int)TB_REC_SIDE_MAX&&l->nr>=(int)TB_REC_SIDE_MAX;
 [pages addObject:full?UnavailableRow(@"add",TIOText(@"board.add"),TIOText(@"board.add.full")):ActionRow(@"add",TIOText(@"board.add"),^{[weak add];})];
 if(l->n2)[controls addObject:ValueRow(@"click",TIOText(@"board.click"),TIOText(tio_board_click_more(l)?@"board.click.more":@"board.end.list"),nil,^{[weak chooseClick];})];
 [controls addObject:ValueRow(@"leftEnd",TIOText(@"board.leftEnd"),TIOBoardEndName(l->beyond_l[0],l->beyond_l[1]),nil,^{[weak chooseEnd:TIO_SIDE_LEFT];})];
 [controls addObject:ValueRow(@"rightEnd",TIOText(@"board.rightEnd"),TIOBoardEndName(l->beyond_r[0],l->beyond_r[1]),nil,^{[weak chooseEnd:TIO_SIDE_RIGHT];})];
 [controls addObject:ValueRow(@"hold",TIOText(@"board.hold"),TIOText(tio_board_hold_last_app(l)?@"board.hold.last":@"board.hold.main"),nil,^{[weak chooseHold];})];
 NSMutableArray *all=[@[Group(nil,@[OwnRow(@"preview",_picture)],nil),Group(TIOText(@"board.pages"),pages,[self note]),Group(TIOText(@"board.controls"),controls,nil)] mutableCopy];
 if(_bar)[all insertObject:Group(nil,@[OwnRow(@"bar",_bar)],nil) atIndex:1];
 NSString *reset=TIOText(@"board.reset"),*no=TIOBoardResetReason(&state);TIOBoardRow *back=no?UnavailableRow(@"reset",reset,no):DestructiveRow(@"reset",reset,^{TIOBoardTable *s=weak;if(s.reset)s.reset();});
 /* No way back to a layout that this app can't read. */
 [all addObject:Group(nil,state.differs&&!state.foreign?@[ActionRow(@"undo",TIOText(@"board.undo"),^{[weak undo];}),back]:@[back],nil)];
 return all;
}
- (void)refresh{[super refresh];if(_drew)_drew();}
- (BOOL)gone{return NO;}   /* it is about whatever draft there is */

/* ---- pages ---- */
- (void)openMain{_shown=0;TIOBoardMainEditor *c=[[TIOBoardMainEditor alloc]initWithDesk:self.desk];c.turn=self.turn;[self.navigationController pushViewController:c animated:YES];}
- (void)openSide:(int)side index:(int)i{
 _shown=TIOBoardPagePosition(side,i,self.desk.layout->nl);   /* so that coming back shows what was changed */
 TIOBoardSideEditor *c=[[TIOBoardSideEditor alloc]initWithDesk:self.desk side:side index:i];c.turn=self.turn;[self.navigationController pushViewController:c animated:YES];
}
- (void)add{
 const TIOBoardLayout *l=self.desk.layout;__weak typeof(self) weak=self;
 if(l->nl>=(int)TB_REC_SIDE_MAX)[self addTo:TIO_SIDE_RIGHT];else if(l->nr>=(int)TB_REC_SIDE_MAX)[self addTo:TIO_SIDE_LEFT];
 else [self ask:TIOBoardAskAdd() then:^(NSInteger right){[weak addTo:right?TIO_SIDE_RIGHT:TIO_SIDE_LEFT];}];
}
- (void)addTo:(int)side{
 __block int i=-1;
 if([self edit:^BOOL(TIOBoardLayout *l){i=tio_board_page_add(l,side,TB_GRID_2X4);return i>=0;}])[self openSide:side index:i];
}
- (BOOL)move:(int)side index:(int)i by:(int)by{
 __block int s=side,k=i;if(![self edit:^BOOL(TIOBoardLayout *l){return tio_board_page_step(l,&s,&k,by);}])return NO;
 UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification,TIOBoardPageName(TIOBoardPagePosition(s,k,self.desk.layout->nl)));return YES;
}
- (void)delete:(int)side index:(int)i{
 const TIOBoardPage *p=PageIn((TIOBoardLayout *)self.desk.layout,side,i);if(!p)return;
 __weak typeof(self) weak=self;
 [self ask:TIOBoardAskDelete(TIOBoardPagePosition(side,i,self.desk.layout->nl),p->n) then:^(NSInteger yes){(void)yes;[weak edit:^BOOL(TIOBoardLayout *l){return tio_board_page_remove(l,side,i);}];}];
}
/* The question names what the glasses hold; also with two layouts, where the page then reads them (edited, below). A reading can find something else there while it is open and leave the draft as it is; the answer then
 * does nothing. Never read and the built-in layout are the same here: the question names the built-in one for both. */
- (void)undo{
 NSData *base=self.desk.drafts.base?:NSData.data;__weak typeof(self) weak=self;
 [self ask:TIOBoardAskUndo(!base.length&&!(_twoLayouts&&_twoLayouts())) then:^(NSInteger yes){
  (void)yes;if(![weak.desk.drafts.base?:NSData.data isEqual:base])return;
  [weak edit:^BOOL(TIOBoardLayout *l){if(!base.length){tio_board_default(l);return YES;}return tio_board_decode(base.bytes,base.length,l,NULL,NULL);}];
 }];
}

- (BOOL)tableView:(UITableView *)t shouldHighlightRowAtIndexPath:(NSIndexPath *)p{return !_locked&&[super tableView:t shouldHighlightRowAtIndexPath:p];}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p{if(!_locked)[super tableView:t didSelectRowAtIndexPath:p];}

/* ---- edit mode ---- */
- (BOOL)isSide:(NSIndexPath *)p{return !_locked&&p.section==self.pagesGroup&&p.row<self.pages&&p.row!=self.desk.layout->nl;}
- (BOOL)tableView:(UITableView *)t canEditRowAtIndexPath:(NSIndexPath *)p{return [self isSide:p];}
- (BOOL)tableView:(UITableView *)t canMoveRowAtIndexPath:(NSIndexPath *)p{return [self isSide:p];}
- (NSString *)tableView:(UITableView *)t titleForDeleteConfirmationButtonForRowAtIndexPath:(NSIndexPath *)p{return TIOText(@"board.delete");}
- (void)tableView:(UITableView *)t commitEditingStyle:(UITableViewCellEditingStyle)style forRowAtIndexPath:(NSIndexPath *)p{
 int side,i;if(style!=UITableViewCellEditingStyleDelete||![self isSide:p]||![self side:&side index:&i ofRow:p.row])return;
 [t reloadRowsAtIndexPaths:@[p] withRowAnimation:UITableViewRowAnimationNone];   /* its delete button closes, whatever the answer is */
 [self delete:side index:i];
}
/* Where a page dropped at a row would go. NO: that side is full, or it is no place for a page. */
- (BOOL)from:(NSInteger)from to:(NSInteger)row side:(int *)side index:(int *)i{
 int was,at,main=self.desk.layout->nl;if(![self side:&was index:&at ofRow:from]||row<0||row>=self.pages)return NO;
 if(was==TIO_SIDE_LEFT)main--;   /* Main's row while the page is lifted */
 *side=row<=main?TIO_SIDE_LEFT:TIO_SIDE_RIGHT;*i=(int)(row<=main?row:row-main-1);
 TIOBoardLayout trial=*self.desk.layout;return tio_board_page_place(&trial,was,at,*side,*i);
}
- (NSIndexPath *)tableView:(UITableView *)t targetIndexPathForMoveFromRowAtIndexPath:(NSIndexPath *)from toProposedIndexPath:(NSIndexPath *)to{
 NSInteger row=to.section<self.pagesGroup?0:to.section>self.pagesGroup?self.pages-1:MIN(to.row,self.pages-1);int side,i;
 return [self from:from.row to:row side:&side index:&i]?At(row,self.pagesGroup):from;
}
- (void)tableView:(UITableView *)t moveRowAtIndexPath:(NSIndexPath *)from toIndexPath:(NSIndexPath *)to{
 int was,at,side,i;(void)[self side:&was index:&at ofRow:from.row];
 if(from.row!=to.row&&[self from:from.row to:to.row side:&side index:&i])[self.desk edit:self.turn by:^BOOL(TIOBoardLayout *l){return tio_board_page_place(l,was,at,side,i);}];
 /* The rows were numbered before the move, and the table is still moving them. */
 __weak typeof(self) weak=self;dispatch_async(dispatch_get_main_queue(),^{[weak refresh];[weak.tableView reloadData];});
}

/* ---- controls ---- */
- (void)chooseClick{
 [self choose:TIOText(@"board.click") footer:nil from:@[[TIOKitChoice choiceWithTitle:TIOText(@"board.end.list") detail:nil],[TIOKitChoice choiceWithTitle:TIOText(@"board.click.more") detail:nil]] current:tio_board_click_more(self.desk.layout) then:^BOOL(TIOBoardLayout *l,NSInteger i){return tio_board_set_click_more(l,i==1);}];
}
- (void)chooseEnd:(int)side{
 const uint8_t *end=side==TIO_SIDE_LEFT?self.desk.layout->beyond_l:self.desk.layout->beyond_r;NSMutableArray *choices=[NSMutableArray new];NSInteger current=-1;
 for(unsigned k=0;k<TIO_BOARD_ENDS;k++){
  const uint8_t *e=tio_board_ends[k];[choices addObject:[TIOKitChoice choiceWithTitle:TIOBoardEndName(e[0],e[1]) detail:TIOBoardEndDetail(e[0],e[1])]];
  if(e[0]==end[0]&&e[1]==end[1])current=(NSInteger)k;
 }
 [self choose:TIOText(side==TIO_SIDE_LEFT?@"board.leftEnd":@"board.rightEnd") footer:TIOText(@"board.end.footer") from:choices current:current then:^BOOL(TIOBoardLayout *l,NSInteger k){return tio_board_set_end(l,side,tio_board_ends[k][0],tio_board_ends[k][1]);}];
}
- (void)chooseHold{
 [self choose:TIOText(@"board.hold") footer:TIOText(@"board.hold.footer") from:@[[TIOKitChoice choiceWithTitle:TIOText(@"board.hold.main") detail:nil],[TIOKitChoice choiceWithTitle:TIOText(@"board.hold.last") detail:TIOText(@"board.hold.last.detail")]] current:tio_board_hold_last_app(self.desk.layout) then:^BOOL(TIOBoardLayout *l,NSInteger i){tio_board_set_hold_last_app(l,i==1);return YES;}];
}
@end

/* The page around the list: its title and buttons, the line and the button at the bottom, and all that has to do with the glasses. The blocks say
 * how the glasses stand; without them it is the app's own link (BoardSend.h). */
@interface TIOBoardHome:UIViewController
- (instancetype)initWithDrafts:(TIOBoardDraft *)drafts link:(TIOBoardLink *)link;
@property(nonatomic,readonly) TIOBoardDesk *desk;
@property(nonatomic,readonly) TIOBoardTable *table;
@property(nonatomic,readonly) TIOBoardBarView *bar;
@property(nonatomic,copy) TIOBoardAbility(^ability)(void);
@property(nonatomic,copy) void(^askGlasses)(void);          /* what they can do */
@property(nonatomic,copy) BOOL(^unasked)(void),(^refused)(void);
@property(nonatomic,copy) TDInstall(^updating)(void);
@end
/* A second tap on Send must not hit the Cancel that has taken its place. */
static const double Settle=.6;
/* An install can start, stop or end, and nobody says so: while there is one, this page looks again after so many seconds. */
static const double Recheck=5;
@implementation TIOBoardHome{
 TIOBoardLink *_link;UIBarButtonItem *_edit;TIOAppPresence *_presence;NSTimer *_again,*_recheck;
 UIView *_foot;NSLayoutConstraint *_above,*_whole;   /* the list ends at the bar, or at the bottom of the page */
 TDInstall _shown;                /* as the bar and the rows show it */
 BOOL _here,_visiting;            /* on the screen; opened and not left, also while a page above it is open */
 TIOBoardAbility _was;NSUInteger _opened;BOOL _wants;   /* what the glasses could do and whose draft it was when this page last looked; their layout is to be read once that is possible */
 BOOL _busy,_edited,_settling,_pressed,_asked;   /* _edited: since the last work ended. _pressed: Send was, and a question may follow. _asked: the open one */
}
- (instancetype)initWithDrafts:(TIOBoardDraft *)drafts link:(TIOBoardLink *)link{
 if(!(self=[super initWithNibName:nil bundle:nil]))return nil;
 _link=link;_desk=[[TIOBoardDesk alloc]initWithDrafts:drafts];_table=[[TIOBoardTable alloc]initWithDesk:_desk];_bar=[TIOBoardBarView new];
 _ability=^{return TIOBoardAbilityNow();};_askGlasses=^{(void)TIOBoardAskGlasses();};_unasked=^{return TIOGlassesUnasked();};_updating=^{return TDGlassesInstall();};_refused=^{return TDGlassesRefused();};
 _table.widgets=^{return TIOBoardWidgetsNow();};_table.todos=^{return TIOBoardWidgetsTodosNow();};
 __weak typeof(self) weak=self;_desk.replaced=^{[weak replaced];};_desk.locked=^BOOL{TIOBoardHome *s=weak;return s&&[s sending];};_desk.edited=^{[weak edited];};
 _desk.song=^TIOBoardSong{TIOBoardHome *s=weak;return s&&s.ability()!=TIOBoardAbilityNotConnected?s->_link.song:TIOBoardSongNotKnown;};
 _table.drew=^{[weak drew];};_table.state=^TIOBoardBarState{TIOBoardHome *s=weak;return s?[s state]:(TIOBoardBarState){0};};_table.reset=^{[weak reset];};
 _table.twoLayouts=^BOOL{TIOBoardHome *s=weak;return s&&s->_link.question==TIOBoardQuestionTwoLayouts;};
 _bar.pressed=^(TIOBoardDo action){[weak pressed:action];};
 return self;
}
- (void)dealloc{[_again invalidate];[_recheck invalidate];}
- (void)viewDidLoad{
 [super viewDidLoad];self.view.backgroundColor=TIODesignColor(TIODesignColorBg);
 [self addChildViewController:_table];UIView *list=_table.view;_foot=[UIView new];UIView *line=[UIView new];line.backgroundColor=TIODesignColor(TIODesignColorSeparator);line.translatesAutoresizingMaskIntoConstraints=NO;[_foot addSubview:line];for(UIView *v in @[list,_foot]){v.translatesAutoresizingMaskIntoConstraints=NO;[self.view addSubview:v];}
 _above=[list.bottomAnchor constraintEqualToAnchor:_foot.topAnchor];_whole=[list.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor];
 [NSLayoutConstraint activateConstraints:@[[list.topAnchor constraintEqualToAnchor:self.view.topAnchor],[list.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],[list.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
  [_foot.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],[_foot.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],[_foot.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
  [line.topAnchor constraintEqualToAnchor:_foot.topAnchor],[line.leadingAnchor constraintEqualToAnchor:_foot.leadingAnchor],[line.trailingAnchor constraintEqualToAnchor:_foot.trailingAnchor],[line.heightAnchor constraintEqualToConstant:1/MAX(1,self.traitCollection.displayScale)]]];
 [_table didMoveToParentViewController:self];[self setContentScrollView:_table.tableView forEdge:NSDirectionalRectEdgeTop];
 _edit=[[UIBarButtonItem alloc]initWithTitle:nil style:UIBarButtonItemStylePlain target:self action:@selector(toggleEdit)];_edit.accessibilityIdentifier=@"board-edit";
 [self words];[self placeBar];[_table refresh];
 NSNotificationCenter *center=NSNotificationCenter.defaultCenter;[center addObserver:self selector:@selector(words) name:TIOUILanguageDidChangeNotification object:nil];[center addObserver:self selector:@selector(heard) name:TIOBoardDidChangeNotification object:nil];
 TIOBoardDraft *drafts=_desk.drafts;__weak typeof(self) weak=self;_presence=[[TIOAppPresence alloc]initWithCenter:center left:^{[drafts flush];} back:^{[weak back];}];
}
- (void)words{self.title=TIOText(@"hub.row.board");TIOAttachInfo(self,self.title,TIOText(@"board.info"));_edit.title=TIOText(self.editing?@"common.done":@"board.edit");}

/* ---- the bar ---- */
/* At the largest text sizes it would cover half the page, so it stands among the rows there. */
- (void)placeBar{
 BOOL inList=LargeText(self.traitCollection);if(_bar.superview&&inList==(_table.bar!=nil))return;
 [_bar removeFromSuperview];_bar.translatesAutoresizingMaskIntoConstraints=NO;_foot.hidden=inList;
 UITableViewCell *cell=nil;if(inList){cell=[[UITableViewCell alloc]initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];cell.selectionStyle=UITableViewCellSelectionStyleNone;}
 UIView *in=cell.contentView?:_foot;[in addSubview:_bar];
 UILayoutGuide *sides=cell?nil:self.view.layoutMarginsGuide;CGFloat side=cell?TIOSpace3:0;
 NSLayoutConstraint *bottom=[_bar.bottomAnchor constraintEqualToAnchor:cell?in.bottomAnchor:self.view.safeAreaLayoutGuide.bottomAnchor constant:cell?-TIOSpace3:-TIOSpace2];if(cell)bottom.priority=UILayoutPriorityRequired-1;
 [NSLayoutConstraint activateConstraints:@[[_bar.topAnchor constraintEqualToAnchor:in.topAnchor constant:TIOSpace3],bottom,
  [_bar.leadingAnchor constraintEqualToAnchor:sides?sides.leadingAnchor:in.leadingAnchor constant:side],[_bar.trailingAnchor constraintEqualToAnchor:sides?sides.trailingAnchor:in.trailingAnchor constant:-side]]];
 _above.active=_whole.active=NO;(cell?_whole:_above).active=YES;_table.bar=cell;
}
- (void)traitCollectionDidChange:(UITraitCollection *)previous{[super traitCollectionDidChange:previous];if(self.isViewLoaded&&LargeText(previous)!=LargeText(self.traitCollection)){[self placeBar];[_table refresh];}}
/* The layout on the phone is on its way, or is about to be replaced by the built-in one. */
- (BOOL)sending{return _link.busy&&_link.work!=TIOBoardWorkRead;}
- (TIOBoardBarState)state{
 TIOBoardDraft *d=_desk.drafts;
 TIOBoardBarState s={.unasked=_unasked(),.updating=_updating(),.refused=_refused(),.canUpdate=TIOGlassesFirmwareOpener(self)!=nil,.ability=_ability(),.work=_link.work,.phase=_link.phase,.outcome=_link.outcome,.edited=_edited,
  .canCancel=_link.canCancel&&!_settling,.step=_link.step,.steps=_link.steps,.guard=_link.guard,.differs=d.differs,.builtIn=d.builtIn,.foreign=d.foreign,.writeFailed=d.writeFailed,.leftPages=_desk.layout->nl};
 if(s.outcome==TIOBoardOutcomeRefused&&!_edited){NSData *sent=[d nextSend:NULL offset:NULL];s.place=tio_board_place(sent.bytes,sent.length,_link.offset);}   /* only while the draft is what was refused */
 return s;
}
/* The list was drawn again: the bar and the buttons follow. */
- (void)drew{
 TIOBoardBarState s=[self state];_shown=s.updating;if([_bar show:TIOBoardBar(&s)]&&_table.bar){_table.taller=YES;[_table measure];}
 BOOL sending=[self sending];_table.locked=sending;if(sending&&self.editing)[self setEditing:NO animated:YES];
 [self showEdit];_edit.enabled=!sending;[self watchUpdate];
}
- (void)watchUpdate{
 BOOL wanted=_here&&_shown!=TDInstallNone;if(wanted==(_recheck!=nil))return;
 [_recheck invalidate];_recheck=nil;if(!wanted)return;
 __weak typeof(self) weak=self;_recheck=[NSTimer scheduledTimerWithTimeInterval:Recheck repeats:YES block:^(NSTimer *t){(void)t;TIOBoardHome *s=weak;if(s&&s.updating()!=s->_shown)[s heard];}];
}
/* Something changed: the glasses, the link, what they answered, or this page is on the screen again. */
- (void)heard{
 if(!self.isViewLoaded)return;
 [_desk stands:_table.turn];
 BOOL busy=_link.busy,ended=_busy&&!busy;_busy=busy;if(busy)_edited=_asked=NO;
 if(_visiting){
  TIOBoardAbility now=_ability(),was=_was;NSUInteger opened=_desk.drafts.opened;
  BOOL back=(was==TIOBoardAbilityNotConnected&&now!=was)||opened!=_opened;_was=now;_opened=opened;
  if(back||(now!=was&&now==TIOBoardAbilityReady))_wants=YES;
  if(back)_askGlasses();   /* others, or the same maybe with other firmware */
  if(_wants&&_ability()==TIOBoardAbilityReady&&[_link read])_wants=NO;
 }
 [_table refresh];
 UIViewController *top=self.navigationController.topViewController;if([top isKindOfClass:TIOBoardMainEditor.class])[(TIOBoardMainEditor *)top refresh];   /* its song row is about the glasses */
 if([self ask])return;
 if(ended&&!_link.busy&&_here)UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification,_bar.look.line);
}
/* The app is in front again. A work that the background ended is looked into. In the background the glasses' last answer is forgotten, also that
 * they are folded or locked, so without anything known of them they are asked once more. */
- (void)back{if(_visiting&&_ability()==TIOBoardAbilityNotKnown)_askGlasses();if(_desk.drafts.pending||(_link.work==TIOBoardWorkRead&&_link.outcome==TIOBoardOutcomeAppLeft))_wants=YES;[self heard];}
- (void)edited{
 _edited=!_link.busy;__weak typeof(self) weak=self;TIOBoardOutcome last=_link.outcome;
 /* The draft is the last known layout again, but the glasses may hold another one: which of two layouts to keep was not answered, nobody said what
  * became of a send, or the last work, such as a reading, ended without their layout. They are read again; not within this call, which may come from a row on the move, and not under an open page. */
 if(!_desk.drafts.differs&&(_link.question==TIOBoardQuestionTwoLayouts||(_desk.drafts.pending&&!_link.busy)||(last!=TIOBoardOutcomeNone&&last!=TIOBoardOutcomeSaved&&last!=TIOBoardOutcomeResetDone))){_wants=YES;if(_here)dispatch_async(dispatch_get_main_queue(),^{[weak heard];});}
 BOOL failed=_desk.drafts.writeFailed;   /* it is written a moment later, and nobody says when that fails */
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(Settle*NSEC_PER_SEC)),dispatch_get_main_queue(),^{TIOBoardHome *s=weak;if(s&&s.desk.drafts.writeFailed!=failed)[s.table refresh];});
}

/* ---- what a press does ---- */
- (void)pressed:(TIOBoardDo)action{
 switch(action){
  case TIOBoardDoSend:[self send:NO];break;
  case TIOBoardDoCancel:[_link cancel];break;
  case TIOBoardDoFirstAsk:TIOAskGlasses(self);break;
  case TIOBoardDoAskStatus:_askGlasses();break;
  case TIOBoardDoRead:(void)[_link read];break;
  case TIOBoardDoFirmware:{dispatch_block_t open=TIOGlassesFirmwareOpener(self);if(open)open();break;}
  case TIOBoardDoReset:[self reset];break;
 }
 [self heard];   /* also when nothing went out: the bar then shows why */
}
- (void)send:(BOOL)confirmed{
 _pressed=YES;if(!confirmed&&_link.question){_asked=NO;return;}
 _settling=YES;__weak typeof(self) weak=self;dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(Settle*NSEC_PER_SEC)),dispatch_get_main_queue(),^{TIOBoardHome *s=weak;if(!s)return;s->_settling=NO;[s.table refresh];});
 (void)[_link sendDraft:confirmed];
}
/* The question says what a reset does in the state that the glasses are in. When a reading finds another state while it is open, the answer does nothing. */
- (void)reset{
 TIOBoardGuardState state=_link.guard.state;__weak typeof(self) weak=self;
 [_table ask:TIOBoardAskReset(_link.guard) then:^(NSInteger yes){(void)yes;TIOBoardHome *s=weak;if(!s||s->_link.guard.state!=state)return;(void)[s->_link reset];[s heard];}];
}
/* Which of two layouts to keep is asked when a reading finds both; the others only after a press of Send. One question for each work, and none over
 * another page or another question. YES: one is open or waits. */
- (BOOL)ask{
 TIOBoardQuestion q=_link.question;if(_link.busy)return NO;
 BOOL due=q!=TIOBoardQuestionNone&&!_asked&&(q==TIOBoardQuestionTwoLayouts||_pressed);if(!due){_pressed=NO;return NO;}
 if(!_here)return YES;
 if(self.presentedViewController){[NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(ask) object:nil];[self performSelector:@selector(ask) withObject:nil afterDelay:Settle];return YES;}
 _asked=YES;_pressed=NO;__weak typeof(self) weak=self;
 [_table ask:TIOBoardAskBeforeSend(q) then:^(NSInteger option){
  TIOBoardHome *s=weak;if(!s||s->_link.question!=q)return;
  if(q!=TIOBoardQuestionTwoLayouts)[s send:YES];else if(option)[s.desk.drafts keepPhone];else [s.desk.drafts takeGlasses];
  [s heard];
 }];
 return YES;
}

/* ---- coming and going ---- */
- (void)viewWillAppear:(BOOL)animated{[super viewWillAppear:animated];[_desk stands:_table.turn];}
- (void)viewDidAppear:(BOOL)animated{
 [super viewDidAppear:animated];_here=YES;
 if(!_visiting){_visiting=_wants=YES;_was=_ability();_opened=_desk.drafts.opened;_askGlasses();}
 [self heard];
 /* "Needs newer firmware" rests on their status, which gets too old after some minutes. */
 __weak typeof(self) weak=self;[_again invalidate];_again=[NSTimer scheduledTimerWithTimeInterval:TDGlassesCapsRefreshSeconds repeats:YES block:^(NSTimer *t){(void)t;[weak askAgain];}];
}
- (void)askAgain{if(_ability()==TIOBoardAbilityNeedsFirmware&&TIOAppPresenceAllows(UIApplication.sharedApplication.applicationState))_askGlasses();}
/* Not on viewWillDisappear: a swipe back that is let go is no leaving. Nor is a page or a sheet above this one. */
- (void)viewDidDisappear:(BOOL)animated{
 [super viewDidDisappear:animated];_here=NO;[_again invalidate];_again=nil;[self watchUpdate];[_desk.drafts flush];
 UINavigationController *nav=self.navigationController;
 if(![nav.viewControllers containsObject:self]||nav.isBeingDismissed||(nav.topViewController==self&&!nav.presentedViewController)){_visiting=NO;[_link cancel];}
}
/* Edit is there while there is a page to move or delete. */
- (void)showEdit{
 BOOL wanted=_desk.layout->nl+_desk.layout->nr>0;if(!_edit)return;
 if(!wanted&&self.editing)[self setEditing:NO animated:NO];
 NSArray *now=self.navigationItem.rightBarButtonItems?:@[];if([now containsObject:_edit]==wanted)return;
 NSMutableArray *items=[now mutableCopy];if(wanted)[items addObject:_edit];else [items removeObject:_edit];
 self.navigationItem.rightBarButtonItems=items;
}
- (void)toggleEdit{[self setEditing:!self.editing animated:YES];}
- (void)setEditing:(BOOL)editing animated:(BOOL)animated{[super setEditing:editing animated:animated];[_table setEditing:editing animated:animated];_edit.title=TIOText(editing?@"common.done":@"board.edit");}
/* The pages under this one were about another draft, and theirs may have no place in this one. */
- (void)replaced{
 _table.turn=_desk.turn;_edited=NO;UINavigationController *nav=self.navigationController;
 if(nav.topViewController!=self&&[nav.viewControllers containsObject:self])[nav popToViewController:self animated:YES];
 if(self.isViewLoaded){[self setEditing:NO animated:NO];[_table refresh];}
}
@end

UIViewController *TIOBoardController(void){return [[TIOBoardHome alloc]initWithDrafts:TIOBoardDraftShared() link:TIOBoardLinkShared()];}
NSString *TIOBoardHubValue(void){return TIOBoardHubWord(TIOBoardLinkShared().guard,TIOBoardDraftShared().differs);}
#if TIO_UI_PREVIEW
#include "preview/BoardFixtures.inc"
#endif
