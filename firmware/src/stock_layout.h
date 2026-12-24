#ifndef TIO_STOCK_LAYOUT_H
#define TIO_STOCK_LAYOUT_H
/* Stock object layout on the tree's one stock base. Every value needs two witnesses in
 * tests/stock_layout_witnesses.json, checked by tests/stock_layout_test.py against the stock AP. At least one is in
 * the stock AP; a second may be a run-time record (an emulator read of unmodified stock), as two values below have.
 * Stock addresses are not here: link.ld, build-inputs.json edits and the active rebase table hold them.
 * Module-owned models (tile ids, wire formats, the module tail) are not here either. */
#if !defined(TD_STOCK_10412) || !defined(TD_STOCK_1055) || !defined(TD_STOCK_10512) || !defined(TD_STOCK_10611) || !defined(TD_STOCK_10722)
#error stock_layout.h: every TD_STOCK_* base define must be set (build.py stock_defines; host tests: tests/host_layout.py)
#endif
#if TD_STOCK_10412 + TD_STOCK_1055 + TD_STOCK_10512 + TD_STOCK_10611 + TD_STOCK_10722 != 1
#error stock_layout.h: exactly one TD_STOCK_* base define must be 1
#endif
#if !TD_STOCK_10722
#error stock_layout.h: no proven layout for this stock base (proven: 1.0.7.22; 1.0.6.11 and 1.0.5.x trees rebuild from their fw/tmgN tags)
#endif

/* Stock carousel menu object: allocated by the module, built by the stock constructor. */
/* Menu object: size of the stock object; the module tail follows it. */
#define TIO_STOCK_MENU_BYTES 0x2bcu
/* Menu object: the root LVGL object. */
#define TIO_STOCK_MENU_ROOT 0x34u
/* Menu object: the selected tile index. */
#define TIO_STOCK_MENU_SELECTED 0x2a0u
/* Menu object: stock's tile vector [begin, end) of TIO_STOCK_MENU_TILE_BYTES records, each with its LVGL object at
   TIO_STOCK_MENU_TILE_OBJ. */
#define TIO_STOCK_MENU_TILE_BEGIN 0x1cu
#define TIO_STOCK_MENU_TILE_END 0x20u
#define TIO_STOCK_MENU_TILE_BYTES 0x28u
/* Stock reaches the tile object only through a register offset, begin plus index times the record size: both witnesses
   are such loads, with the base and the index proven by their dataflow (the record transform). */
#define TIO_STOCK_MENU_TILE_OBJ 0x0u
/* Menu object (the records hook): stock's app record vector, three words (begin, end,
   capacity) from TIO_STOCK_MENU_RECORDS, TIO_STOCK_RECORD_BYTES per record: a libc++ string id at +0 (short form when bit 0
   of byte 0 is clear: at most TIO_STOCK_STRING_SHORT_MAX characters), the launch gate type at TIO_STOCK_RECORD_TYPE and
   stock's hide flag at TIO_STOCK_RECORD_HIDE. A tile's image object is at TIO_STOCK_MENU_TILE_IMAGE in its tile record.
   The motion state keeps the knob listener's user word (the menu) at TIO_STOCK_MOTION_USER. Static readings of the
   1.0.7.22 image. */
#define TIO_STOCK_MENU_RECORDS 0x4u
#define TIO_STOCK_RECORD_BYTES 0x14u
#define TIO_STOCK_RECORD_TYPE 0xcu
#define TIO_STOCK_RECORD_HIDE 0x10u
#define TIO_STOCK_STRING_SHORT_MAX 10u
/* The long form of that string (bit 0 of byte 0 set): the length word and the word with the text's address. */
#define TIO_STOCK_STRING_LONG_LENGTH 0x4u
#define TIO_STOCK_STRING_LONG_TEXT 0x8u
/* 1.0.7.22: one static witness (the per-tile builder's store) and a run-time second witness, a read of the menu object in the
   emulator (tile 0's word here is the image object the builder creates for it). The only other static access at this
   offset of a tile record is the tile vector resize, which moves every record word by word: it shows a word here, not
   that the word is the image. */
#define TIO_STOCK_MENU_TILE_IMAGE 0x4u
#define TIO_STOCK_MOTION_USER 0x68u
#define TIO_STOCK_MANAGER_ROOT 0x0u
#define TIO_STOCK_MENU_TILE_LABEL 0x8u
#define TIO_STOCK_MENU_PLUGINS 0x10u
#define TIO_STOCK_MENU_PLUGINS_END 0x14u
#define TIO_STOCK_PLUGIN_BYTES 0x28u
#define TIO_STOCK_IMAGE_INFO_W 0x4u
#define TIO_STOCK_IMAGE_INFO_H 0x6u
#define TIO_STOCK_IMAGE_INFO_BYTES 0xcu
/* Menu object: the embedded carousel motion state. */
#define TIO_STOCK_MENU_MOTION 0x230u
/* Menu object: the word the stock constructor leaves at -1, and the item count it gives the motion state
   (stored at TIO_STOCK_MOTION_COUNT). The module's arm check reads both right after the constructor (menu10.c
   m8_hook_ctor). What the -1 word means is not proven. The count has one static witness, the constructor's call of
   its motion init, and a run-time second witness, a read of the menu object in the emulator (9 where the constructor
   stores it, in two cold boots: at the constructor's return and after the build; there are also 9 built
   records and 9 tiles, a different quantity that agrees). */
#define TIO_STOCK_MENU_CTOR_MARK 0x2a4u
#define TIO_STOCK_MENU_CTOR_COUNT 9u
/* Carousel motion state: the item count. */
#define TIO_STOCK_MOTION_COUNT 0x0u
/* Carousel motion state: the position the row is drawn at, in tiles (a float). */
#define TIO_STOCK_MOTION_POSITION 0x10u
/* Carousel motion state: the knob's running sum, in tiles (a float). It stands on the selected tile after every change of tile and after
   100 ms of rest, and runs on past either end. */
#define TIO_STOCK_MOTION_ACCUMULATOR 0x14u

/* View manager, LVGL timer, LVGL event, keys and encoder. */
/* View manager: the carousel menu object. */
#define TIO_STOCK_MANAGER_MENU 0x20u
/* View manager: its state word. */
#define TIO_STOCK_MANAGER_STATE 0x2cu
/* View manager: the return word; stock stores 1 there before it leaves the app list for the board, and its appear step
   reads it. */
#define TIO_STOCK_MANAGER_RETURN_HOME 0x48u
/* Shortcut chooser (new on 1.0.7.22; link.ld stock_chooser returns the one object): its full-screen cover, an LVGL object on
   top of whatever the launcher shows. NULL unless the chooser is up: the show stores it, the close and the cover's delete
   event clear it. */
#define TIO_STOCK_CHOOSER_COVER 0x4u
/* LVGL timer: the callback. */
#define TIO_STOCK_TIMER_CB 0x8u
/* LVGL timer: the user data. */
#define TIO_STOCK_TIMER_USER 0xcu
/* Service registry value (a service object, the result of the registry find): its state store, NULL until the service's
 * start creates it. */
#define TIO_STOCK_SERVICE_STORE 0x14u
/* Recorder service state store: the state byte (1 recording, 2 paused, 3 stopped). */
#define TIO_STOCK_RECORDER_STATE 0x8u
/* LVGL event: the event code (16 bits). */
#define TIO_STOCK_EVENT_CODE 0x8u
/* LVGL event: the parameter pointer. */
#define TIO_STOCK_EVENT_PARAM 0x10u
/* LVGL event: the key event code. */
#define TIO_STOCK_EVENT_KEY 0xeu
/* Key id: the confirm key that key events carry. */
#define TIO_STOCK_KEY_CONFIRM 0x3au
/* Key id: the back key that key events carry. */
#define TIO_STOCK_KEY_BACK 0x3bu
/* Key id: the knob's step forward, as a focused object in editing mode gets it (LVGL's right key). */
/* 1.0.7.22: the same value (read in the app-list key handler and the group-send callers). */
#define TIO_STOCK_KEY_RIGHT 0x13u
/* Key id: the knob's step back (LVGL's left key). */
/* 1.0.7.22: the same value (read in the app-list key handler and the group-send callers). */
#define TIO_STOCK_KEY_LEFT 0x14u
/* Encoder input driver: the step count (16 bits, signed). */
#define TIO_STOCK_ENCODER_STEP 0x6u
/* Encoder input driver: nonzero when the wheel direction is reversed (a byte). */
#define TIO_STOCK_ENCODER_REVERSE 0x9u
/* LVGL event: the code sent to an object, and to each of its children, as it is deleted. */
#define TIO_STOCK_EVENT_DELETE 0x24u
/* LVGL object flag: hidden (the stock menu's hide sets it on its root, its show clears it). */
#define TIO_STOCK_OBJ_FLAG_HIDDEN 1u
/* LVGL object: its special attributes (children list), NULL until the object has had a child. */
#define TIO_STOCK_OBJ_SPEC_ATTR 0x8u
/* LVGL special attributes: the children array, in creation order (the last child is drawn on top). */
#define TIO_STOCK_SPEC_CHILDREN 0x0u
/* LVGL special attributes: the child count (16 bits). */
#define TIO_STOCK_SPEC_CHILD_CNT 0x2cu
/* View manager: the state value while the carousel menu is open. 1.0.7.22: the same value. */
#define TIO_STOCK_MANAGER_MENU_OPEN 1u
/* Neck-monitor RPMsg envelope (both directions to the Bluetooth core): the u16 message type (stock switches on its low
   byte) and the u32 payload length after it; the payload follows the 8-byte header. */
#define TIO_STOCK_NECK_MSG_TYPE 0x0u
#define TIO_STOCK_NECK_MSG_LEN 0x4u
/* Focus mode manager: its overlay view object. */
#define TIO_STOCK_FOCUS_MGR_OVERLAY 0x4u
/* Focus mode overlay view: its LVGL root object (on the sys layer). */
#define TIO_STOCK_FOCUS_OVERLAY_ROOT 0x4u
/* Focus mode overlay view: the text label of each page (an LVGL label; NULL until the page builder makes the pages, zeroed
   by the constructor). Page 0, focus mode switched on. */
#define TIO_STOCK_FOCUS_OVERLAY_LABEL_ON 0x30u
/* Focus mode overlay view: the label of page 1, the hint shown when the display wakes while focus mode is on. */
#define TIO_STOCK_FOCUS_OVERLAY_LABEL_WAKE 0x34u
/* Focus mode overlay view: the first label of page 3, shown while the knob is held to leave focus mode. */
#define TIO_STOCK_FOCUS_OVERLAY_LABEL_HOLD 0x38u
/* Focus mode overlay view: the second label of page 3, shown while the phone switches focus mode off. */
#define TIO_STOCK_FOCUS_OVERLAY_LABEL_REMOTE 0x3cu
/* Focus mode overlay view: the label of page 4, focus mode switched off. */
#define TIO_STOCK_FOCUS_OVERLAY_LABEL_OFF 0x40u
/* Focus mode overlay view: the label of page 2, the hint that focus mode must be left from the phone. */
#define TIO_STOCK_FOCUS_OVERLAY_LABEL_PHONE 0x44u
/* Focus mode overlay view: its lottie object (the moon and the hold progress), NULL until the lottie is created. */
#define TIO_STOCK_FOCUS_OVERLAY_LOTTIE 0x54u
/* Focus mode overlay view: the lottie data pointer the pack loader returned (kept until the overlay is torn down). */
#define TIO_STOCK_FOCUS_OVERLAY_LOTTIE_DATA 0x58u
/* Notification page (the singleton the knob paging reads): its root object, the card object's parent. */
#define TIO_STOCK_NOTIF_CARD_ROOT 0x8u
/* Notification page: nonzero while the page is shown (a byte; zero from the constructor, cleared by the final hide). */
#define TIO_STOCK_NOTIF_CARD_SHOWN 0xcu
/* Notification page: the NotificationService it reports to (zeroed when the page is destroyed). */
#define TIO_STOCK_NOTIF_CARD_SERVICE 0x10u
/* Notification page: the focusable card object (made when the page is built). */
#define TIO_STOCK_NOTIF_CARD_OBJ 0x48u
/* Notification page: nonzero while its item copy holds an item (a byte). */
#define TIO_STOCK_NOTIF_CARD_VALID 0x60u
/* Notification page: the item's kind (a byte): 1 a notification, 2 a suggestion. */
#define TIO_STOCK_NOTIF_CARD_KIND 0x61u
/* Notification page: nonzero while the item has the reply bar (a byte). */
#define TIO_STOCK_NOTIF_CARD_REPLY 0x10cu
/* Notification page: the card panel (the page build makes it on the card object; the card build puts the content
   container and the icon on it). */
#define TIO_STOCK_NOTIF_CARD_PANEL 0x294u
/* Notification page: the content container (hidden for a suggestion and for the flight widget's card). */
#define TIO_STOCK_NOTIF_CARD_CONTENT 0x298u
/* Notification page: the 24 px icon, an image on the panel. */
#define TIO_STOCK_NOTIF_CARD_ICON 0x29cu
/* Notification page: the title text label. */
#define TIO_STOCK_NOTIF_CARD_TITLE 0x2a0u
/* Notification page: the subtitle text label. */
#define TIO_STOCK_NOTIF_CARD_SUBTITLE 0x2a4u
/* Notification page: the divider object between the app name and the subtitle. */
#define TIO_STOCK_NOTIF_CARD_DIVIDER 0x2a8u
/* Notification page: the app name text label. */
#define TIO_STOCK_NOTIF_CARD_APPNAME 0x2acu
/* Notification page: the body text label. */
#define TIO_STOCK_NOTIF_CARD_BODY 0x2b0u
/* Notification page: the reply bar (the reply bar build makes it on the card object). */
#define TIO_STOCK_NOTIF_CARD_REPLY_BAR 0x2b4u
/* NotificationService, one card in its queue or on its way there (tryShowNextItem and handleIncomingDisplayItem pass it): the
   kind (a byte): 1 a notification, 2 to 4 the other cards. */
#define TIO_STOCK_NOTIF_ITEM_KIND 0x4u
/* NotificationService item: the notification itself, which stock's text test takes. */
#define TIO_STOCK_NOTIF_ITEM_DATA 0x8u
/* NotificationService item: the notification's UID, a libc++ string. From the phone (ANCS) it is the UID in decimal. */
#define TIO_STOCK_NOTIF_ITEM_UID 0x10u
/* NotificationService item: the tick (stream_tick) at which the glasses received it. */
#define TIO_STOCK_NOTIF_ITEM_TICK 0x104u
/* NotificationService: its display timer (an LVGL timer; NULL while none runs, cleared when a hide starts). */
#define TIO_STOCK_NOTIF_SVC_DISPLAY_TIMER 0xa8u
/* NotificationService: message reply is on (a byte, the stored switch; not whether its Bluetooth link is up). */
#define TIO_STOCK_NOTIF_SVC_TEXT_REPLY 0x11fu
/* NotificationService: the focusTime setting in seconds (a byte), the display time after a knob step on the card. */
#define TIO_STOCK_NOTIF_SVC_FOCUS_SECONDS 0x3du
/* LVGL label long mode: wrap (lines break, nothing is cut). */
#define TIO_STOCK_LABEL_LONG_WRAP 0u
/* LVGL label long mode: dots (the text is cut at the label's height with "..."). */
#define TIO_STOCK_LABEL_LONG_DOT 1u

/* LVGL global, draw units, display and layers. */
/* LVGL global: the head of the draw-unit list. */
#define TIO_STOCK_LVGL_DRAW_UNITS 0x124u
/* Draw unit: the next draw unit. */
#define TIO_STOCK_DRAW_UNIT_NEXT 0x0u
/* Draw unit: the dispatch callback. */
#define TIO_STOCK_DRAW_UNIT_DISPATCH 0xcu
/* Draw unit: the task it is drawing. */
#define TIO_STOCK_DRAW_UNIT_TASK 0x18u
/* Draw unit: size of a draw unit. */
#define TIO_STOCK_DRAW_UNIT_BYTES 0x20u
/* Display: the head of its layer list. */
#define TIO_STOCK_DISPLAY_LAYERS 0x2a0u
/* Layer: the next layer. */
#define TIO_STOCK_LAYER_NEXT 0x40u
/* Layer: the head of its draw-task list. */
#define TIO_STOCK_LAYER_TASKS 0x38u
/* LVGL global: memory in use. */
#define TIO_STOCK_LVGL_MEM_USED 0x1bcu
/* LVGL global: peak memory in use. */
#define TIO_STOCK_LVGL_MEM_PEAK 0x1c0u
/* Display: the active screen object slot. */
#define TIO_STOCK_DISPLAY_SCREEN 0x2b0u
/* Display: the top layer object slot. */
#define TIO_STOCK_DISPLAY_TOP 0x2c0u
/* Display: the sys layer object slot. */
#define TIO_STOCK_DISPLAY_SYS 0x2c4u

/* LVGL indev data (lv_indev_data_t) as the RayNeo keypad and wheel read callbacks fill it, and the wheel driver ctx. */
/* Indev data: the key (u32). */
#define TIO_STOCK_INDEV_DATA_KEY 0x8u
/* Indev data: the encoder step (i16). */
#define TIO_STOCK_INDEV_DATA_ENC_DIFF 0x10u
/* Indev data: pressed or released (u8). */
#define TIO_STOCK_INDEV_DATA_STATE 0x12u
/* Indev data: read again before processing (u8). */
#define TIO_STOCK_INDEV_DATA_CONTINUE 0x13u
/* Wheel driver ctx (the indev driver data): the wheel topic fd (int). */
#define TIO_STOCK_WHEEL_FD 0x0u

/* LVGL image decoder descriptor (filled by the decoder open function) and image decoder. */
/* Image decoder descriptor: its size. */
#define TIO_STOCK_IMAGE_DSC_BYTES 0x4cu
/* Image decoder descriptor: the decoder that open selected. */
#define TIO_STOCK_IMAGE_DSC_DECODER 0x0u
/* Image decoder descriptor: the colour format byte of the image header the decoder reported. */
#define TIO_STOCK_IMAGE_DSC_CF 0x21u
/* Image decoder descriptor: the image width (16 bits) in that header. */
#define TIO_STOCK_IMAGE_DSC_WIDTH 0x24u
/* Image decoder descriptor: the image height (16 bits) in that header. */
#define TIO_STOCK_IMAGE_DSC_HEIGHT 0x26u
/* Image decoder descriptor: the decoded image buffer. */
#define TIO_STOCK_IMAGE_DSC_DECODED 0x2cu
/* Image decoder: its name string. */
#define TIO_STOCK_IMAGE_DECODER_NAME 0x10u

/* LVGL font (lv_font_t), the font manager node that holds one, and the built-in plain-text (fmt_txt) font format. */
/* Font manager node: the LVGL font it holds. */
#define TIO_STOCK_FONT_NODE_FONT 0x78u
/* Font manager node: its font size in pixels (a byte). */
#define TIO_STOCK_FONT_NODE_SIZE 0x2du
/* Font manager: the regular style, the third argument of the node finder (it matches the node's style). */
#define TIO_STOCK_FONT_STYLE_REGULAR 0u
/* Font manager: the text font size in pixels, one of the sizes the getters keep a cached font for. */
#define TIO_STOCK_FONT_SIZE_TEXT 20u
/* Font manager: the title font size in pixels, one of the sizes the getters keep a cached font for. */
#define TIO_STOCK_FONT_SIZE_TITLE 24u
/* LVGL font: its size. */
#define TIO_STOCK_LV_FONT_BYTES 0x24u
/* LVGL font: the glyph descriptor callback. */
#define TIO_STOCK_LV_FONT_GET_GLYPH_DSC 0x0u
/* LVGL font: the glyph bitmap callback. */
#define TIO_STOCK_LV_FONT_GET_GLYPH_BITMAP 0x4u
/* LVGL font: the glyph release callback (NULL is allowed). */
#define TIO_STOCK_LV_FONT_RELEASE_GLYPH 0x8u
/* LVGL font: the line height in pixels (32 bits). */
#define TIO_STOCK_LV_FONT_LINE_HEIGHT 0xcu
/* LVGL font: the baseline in pixels above the bottom of the line (32 bits). */
#define TIO_STOCK_LV_FONT_BASE_LINE 0x10u
/* LVGL font: the byte holding the subpixel mode (bits 0 and 1) and the kerning-off bit (bit 2). */
#define TIO_STOCK_LV_FONT_FLAGS 0x14u
/* LVGL font: the underline position (a signed byte). */
#define TIO_STOCK_LV_FONT_UNDERLINE_POSITION 0x15u
/* LVGL font: the underline thickness (a signed byte). */
#define TIO_STOCK_LV_FONT_UNDERLINE_THICKNESS 0x16u
/* LVGL font: the format descriptor that its callbacks read. */
#define TIO_STOCK_LV_FONT_DSC 0x18u
/* LVGL font: the fallback font, asked for a glyph this font does not have. */
#define TIO_STOCK_LV_FONT_FALLBACK 0x1cu
/* LVGL font: the user data pointer. */
#define TIO_STOCK_LV_FONT_USER_DATA 0x20u
/* Plain-text font descriptor: the glyph record array. */
#define TIO_STOCK_FMT_TXT_GLYPH_DSC 0x4u
/* Plain-text font descriptor: the 16-bit field word (cmap count, bits per pixel, kern classes, bitmap format). */
#define TIO_STOCK_FMT_TXT_BITFIELD 0x12u
/* Plain-text glyph record: its size. */
#define TIO_STOCK_FMT_TXT_GLYPH_BYTES 8u
/* Plain-text glyph record: the box width in pixels (a byte). */
#define TIO_STOCK_FMT_TXT_GLYPH_BOX_W 0x4u
/* Plain-text glyph record: the box height in pixels (a byte). */
#define TIO_STOCK_FMT_TXT_GLYPH_BOX_H 0x5u

/* Light sensor sample: the light manager's cached copy that the latest-light getter (link.ld tio_light_latest) returns. */
/* Light sample: size of the sample the getter copies out. */
#define TIO_STOCK_LIGHT_SAMPLE_BYTES 0x10u
/* Light sample: the lux value (a float). */
/* 1.0.7.22: the same value, in the reader and in the producer. */
#define TIO_STOCK_LIGHT_SAMPLE_LUX 0x8u

/* Message queue, queued message and file callback table. */
/* Message queue: the highest module id a send accepts (ids start at 1). */
#define TIO_STOCK_QUEUE_MODULE_MAX 0x16u
/* Message queue: the launcher module's id. */
#define TIO_STOCK_QUEUE_LAUNCHER 1u
/* Launcher message handler: number of message ids its dispatcher handles (1 to this value). */
#define TIO_STOCK_MESSAGE_ID_MAX 0x36u
/* Launcher message handler: the id of a raw phone-link payload message. */
#define TIO_STOCK_MESSAGE_RNLINK 1u
/* Queued message: the message id. */
#define TIO_STOCK_MESSAGE_ID 0x0u
/* Queued message: the data pointer. */
#define TIO_STOCK_MESSAGE_DATA 0x4u
/* Queued message: the data length. */
#define TIO_STOCK_MESSAGE_LENGTH 0x8u
/* Queued message: the release function for the data. Zero selects stock's deep-copy path: when data and length are
 * non-zero, the queue copies the data into its own allocation and frees that copy with its own release function.
 * Non-zero: the data pointer and this function are stored as given, with no copy. */
#define TIO_STOCK_MESSAGE_RELEASE 0x14u
/* File callback table: the receive callback. */
#define TIO_STOCK_FILE_CB_RECEIVE 0x18u

/* Phone link. */
/* Phone link: the connection status bit that the stock send requires (the query returns nonzero when it is set). */
#define TIO_STOCK_LINK_CONNECTED 0x80u
/* Phone link: the connection status bit of the iPhone's iAP2 session. While it is set, stock sends to an iPhone over
 * Bluetooth Classic, not over BLE. */
#define TIO_STOCK_LINK_IAP2 0x40u
/* Phone link: the business id that stock registers its payload receive callbacks on and sends its own payloads with. */
#define TIO_STOCK_RNLINK_BUSINESS 15u

/* Flash dump (dump-v1): the file transfer messages, folders and device nodes it reads. */
/* File transfer message (decoded): its kind. */
#define TIO_STOCK_FILE_MSG_KIND 0xcu
/* File transfer message (decoded): the body pointer. */
#define TIO_STOCK_FILE_MSG_BODY 0x10u
/* File transfer message body, every kind: the uuid string pointer. */
#define TIO_STOCK_FILE_BODY_UUID 0xcu
/* Chunk request body: the chunk id. */
#define TIO_STOCK_FILE_REQ_ID 0x10u
/* Chunk request body: the start offset (64-bit). */
#define TIO_STOCK_FILE_REQ_START 0x18u
/* Chunk request body: the byte count. */
#define TIO_STOCK_FILE_REQ_SIZE 0x20u
/* File sender state: the byte that is set while stock sends a file. */
#define TIO_STOCK_FILE_SENDING 0x2b0u
/* Inode of a device node: the driver or device pointer. */
#define TIO_STOCK_INODE_DEVICE 0x10u
/* Folder entry: the type byte (the first byte) of a folder. */
#define TIO_STOCK_DIRENT_FOLDER 0x4u
/* Folder entry: the name. */
#define TIO_STOCK_DIRENT_NAME 0x1u
/* File status: the size in bytes (64-bit). */
#define TIO_STOCK_STAT_BYTES 0x20u

/* Screenshot (dump-v1/dump_shot.c): stock's display state, read only. A scan buffer holds 4 bits per pixel, a row of it a
   margin, the 540 pixels and a margin. Its three buffers and the bases of the offsets below are the words of the
   stock_lcd_*_ldr rows in link.ld. */
#define TIO_STOCK_LCD_ROW_BYTES 0x12eu
#define TIO_STOCK_LCD_MARGIN 0x10u
/* Display state: the panel's row of the picture's first row (signed), used when a frame is sent in part or per eye. */
#define TIO_STOCK_LCD_PANEL_ROW 0x0u
/* Display state: not 0 when the two eye buffers hold the last frame. */
#define TIO_STOCK_LCD_EYES 0xb2u
/* Display state: how the last frame was sent: 0 whole, 1 in part, 2 per eye from the main buffer, 3 per eye. */
#define TIO_STOCK_LCD_SELECTOR 0xc4u
/* Display state: each eye's shift, signed, 1 is one byte (2 pixels), at most the margin. */
#define TIO_STOCK_LCD_SHIFT_LEFT 0xc7u
#define TIO_STOCK_LCD_SHIFT_RIGHT 0xc8u
/* Frame state: the frames handed over and not yet sent; a whole redraw owed. */
#define TIO_STOCK_LCD_WAITING 0x1e4u
#define TIO_STOCK_LCD_REFRESH 0x298u
/* Frame state: the number of the frame in the first of two slots; the second slot is one slot's bytes further. */
#define TIO_STOCK_LCD_FRAME_NUMBER 0x8cu
#define TIO_STOCK_LCD_FRAME_BYTES 0xb4u
/* Frame state: the memory that the frame in the first slot was drawn into; the first of the two memories LVGL draws in. */
#define TIO_STOCK_LCD_FRAME_FROM 0x7cu
#define TIO_STOCK_LCD_FIRST_MEMORY 0x60u
/* Panel state: not 0 while the panels are on. */
#define TIO_STOCK_LCD_PANEL_ON 0x40u

#if TIO_STOCK_QUEUE_LAUNCHER < 1 || TIO_STOCK_QUEUE_LAUNCHER > TIO_STOCK_QUEUE_MODULE_MAX
#error stock_layout.h: the launcher queue id is outside stock's module range
#endif
#endif
