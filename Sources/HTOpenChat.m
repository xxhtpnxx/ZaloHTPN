// Mở cuộc trò chuyện bằng hàm có sẵn của Zalo (ChatUIManager), rồi kiểm tra lại đúng mã chat.
#import "HTUI.h"

static NSString *gLog = @"chưa thử";
NSString *HTOpenChatLog(void) { return gLog; }

static void HTAlert(UIWindowScene *scene, NSString *title, NSString *message) {
    for (UIWindow *w in scene.windows) {
        if (![w isKindOfClass:HTOverlayWindow.class]) continue;
        UIViewController *root = w.rootViewController;
        if (root.presentedViewController) return;
        UIAlertController *a = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
        [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
        [root presentViewController:a animated:YES completion:nil];
        return;
    }
}

static BOOL HTShowing(UIWindowScene *scene, HTCustomer *c) {
    HTThread *t = [HTThread currentInScene:scene];
    return t.key.length && [t.key isEqualToString:c.threadKey];
}

/// Gọi +[ChatUIManager <tên>:(NSString *)]. NO nếu Zalo bản này không có hàm hoặc hàm đổi kiểu tham số.
static BOOL HTNavigate(NSString *name, NSString *rowID) {
    Class manager = NSClassFromString(@"ChatUIManager");
    SEL sel = NSSelectorFromString(name);
    if (!manager || ![manager respondsToSelector:sel]) return NO;
    NSMethodSignature *sig = [manager methodSignatureForSelector:sel];
    if (sig.numberOfArguments != 3 || [sig getArgumentTypeAtIndex:2][0] != '@') return NO;
    NSInvocation *inv = [NSInvocation invocationWithMethodSignature:sig];
    inv.selector = sel;
    [inv setArgument:&rowID atIndex:2];
    @try {
        [inv invokeWithTarget:manager];
        return YES;
    } @catch (NSException *e) {
        return NO;
    }
}

void HTOpenChatInScene(HTCustomer *c, UIWindowScene *scene) {
    NSArray *parts = [c.threadLink componentsSeparatedByString:@":"];
    if (parts.count != 2 || HTShowing(scene, c)) return;
    BOOL group = [parts[0] isEqualToString:@"2"];
    BOOL called = HTNavigate(group ? @"navigateToChatGroupViewWithGroupId:" : @"navigateToChatSingleViewWithUserId:", parts[1]);
    gLog = called ? @"đã gọi, đang chờ" : @"không có hàm mở chat";
    if (!called) {
        HTAlert(scene, @"Không mở được cuộc trò chuyện", @"Bản Zalo này đã đổi cách mở chat. Vào danh sách khách → ⋯ → Copy thông tin chẩn đoán rồi gửi lại để sửa.");
        return;
    }
    __block int ticks = 0;
    [NSTimer scheduledTimerWithTimeInterval:0.25 repeats:YES block:^(NSTimer *timer) {
        if (HTShowing(scene, c)) { [timer invalidate]; gLog = @"đúng chat"; return; }
        if (++ticks < 24) return;
        [timer invalidate];
        BOOL other = [HTThread currentInScene:scene] != nil;
        gLog = other ? @"ra chat khác" : @"không mở chat";
        NSString *who = c.name.length ? c.name : c.phone;
        if (other) HTAlert(scene, @"Kiểm tra lại người nhận", [NSString stringWithFormat:@"Chat đang mở không phải của %@. Xem kỹ tên trước khi nhắn.", who]);
        else HTAlert(scene, @"Không mở được cuộc trò chuyện", @"Nếu chat này đang bị ẩn bằng mã PIN thì bạn mở tay trong Zalo giúp nhé.");
    }];
}

void HTOpenChat(HTCustomer *c, UIViewController *from) {
    UIWindowScene *scene = from.view.window.windowScene;
    NSArray *parts = [c.threadLink componentsSeparatedByString:@":"];
    if (parts.count != 2 || ![parts[1] length]) {
        HTShowError(from, @"Thẻ này chưa có mã chat. Bạn mở chat đó trong Zalo, bấm nút nổi rồi bấm Lưu.", nil);
        return;
    }
    [from.navigationController dismissViewControllerAnimated:YES completion:^{ HTOpenChatInScene(c, scene); }];
}
