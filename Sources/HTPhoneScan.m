#import "HTPhoneScan.h"
#import "HTHistory.h"
#import "HTParser.h"

@implementation HTFoundPhone
@end

static NSMutableDictionary<NSString *, NSMutableDictionary<NSString *, NSNumber *> *> *HTResults(void) {
    static NSMutableDictionary *d;
    if (!d) d = [NSMutableDictionary dictionary];
    return d;
}

static NSString *HTSlot(HTThread *t) { return t.key.length ? t.key : [@"name:" stringByAppendingString:t.title]; }

/// Danh sách tin nhắn: khung cuộn cao nhất trong màn hình chat.
static UIScrollView *HTMessageList(UIWindowScene *scene) {
    UIViewController *vc = [HTThread chatControllerInScene:scene];
    if (!vc.viewIfLoaded.window) return nil;
    // Nhớ danh sách của màn hình đang mở, khỏi dò lại cây view mỗi lần.
    static __weak UIViewController *lastVC;
    static __weak UIScrollView *lastList;
    UIScrollView *known = lastList;
    if (vc == lastVC && known.window && !known.hidden && known.bounds.size.height > 250) return known;
    UIScrollView *best = nil;
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:vc.view];
    for (NSUInteger i = 0; i < queue.count && i < 800; i++) {
        UIView *v = queue[i];
        if (v.hidden) continue;
        if ([v isKindOfClass:UIScrollView.class] && v.bounds.size.height > 250 && v.bounds.size.width > vc.view.bounds.size.width * 0.6) {
            if (v.bounds.size.height > best.bounds.size.height) best = (UIScrollView *)v;
            continue; // không đi vào trong danh sách
        }
        [queue addObjectsFromArray:v.subviews];
    }
    lastVC = vc;
    lastList = best;
    return best;
}

static HTSender HTSide(UIView *view, UIScrollView *list) {
    // Tính theo khung nhìn thấy bên ngoài, vì danh sách có thể bị xoay ngược 180 độ.
    CGRect r = [view convertRect:view.bounds toView:list.superview];
    CGFloat left = CGRectGetMinX(r) - CGRectGetMinX(list.frame), right = CGRectGetMaxX(list.frame) - CGRectGetMaxX(r);
    if (CGRectGetWidth(r) > list.bounds.size.width * 0.85 || fabs(left - right) < 12) return HTSenderUnknown;
    return left < right ? HTSenderCustomer : HTSenderMe;
}

/// Chữ của một view: nhãn, ô chữ, hoặc view tự vẽ có thuộc tính text/attributedText, cuối cùng là nhãn trợ năng.
static NSString *HTTextOf(UIView *view) {
    for (NSString *name in @[@"text", @"attributedText"]) {
        SEL sel = NSSelectorFromString(name);
        NSMethodSignature *sig = [view respondsToSelector:sel] ? [view methodSignatureForSelector:sel] : nil;
        if (!sig || sig.numberOfArguments != 2 || sig.methodReturnType[0] != '@') continue;
        id value = ((id (*)(id, SEL))[view methodForSelector:sel])(view, sel);
        if ([value isKindOfClass:NSAttributedString.class]) value = [value string];
        if ([value isKindOfClass:NSString.class] && [value length]) return value;
    }
    return view.accessibilityLabel;
}

static void HTWalk(UIView *view, UIScrollView *list, int *budget, void (^block)(NSString *text, UIView *view)) {
    if (view.hidden || view.alpha < 0.05 || --*budget < 0) return;
    NSString *text = HTTextOf(view);
    if (text.length) block(text, view);
    for (UIView *sub in view.subviews) HTWalk(sub, list, budget, block);
}

static NSArray<UIView *> *HTVisibleRows(UIScrollView *list) {
    NSMutableArray *rows = [NSMutableArray array];
    for (UIView *v in list.subviews)
        if (CGRectIntersectsRect([v convertRect:v.bounds toView:list], list.bounds)) [rows addObject:v];
    return rows;
}

@implementation HTPhoneScan

static NSUInteger gRun; // tăng lên để hủy lượt quét đang chạy

+ (void)scanIfChanged:(HTThread *)thread scene:(UIWindowScene *)scene {
    static NSString *last;
    static int repeats;
    UIScrollView *list = thread ? HTMessageList(scene) : nil;
    if (!list) return;
    NSString *now = [NSString stringWithFormat:@"%@|%p|%.0f|%.0f|%lu", HTSlot(thread), list, list.contentOffset.y, list.contentSize.height,
                     (unsigned long)list.subviews.count];
    BOOL same = [now isEqualToString:last];
    repeats = same ? repeats + 1 : 0;
    last = now;
    // Chữ trong tin có thể hiện trễ hơn khung, nên quét thêm hai lần sau khi danh sách đứng yên rồi thôi.
    if (repeats <= 2) [self scanVisible:thread scene:scene];
}

+ (void)scanVisible:(HTThread *)thread scene:(UIWindowScene *)scene {
    UIScrollView *list = HTMessageList(scene);
    if (!thread || !list) return;
    NSMutableDictionary *found = HTResults()[HTSlot(thread)] ?: [NSMutableDictionary dictionary];
    if (thread.profilePhone) found[thread.profilePhone] = @(HTSenderProfile);
    int budget = 4000;
    void (^add)(NSString *, HTSender) = ^(NSString *text, HTSender side) {
        // Trong nhóm có nhiều người, số bên trái chưa chắc là của khách.
        if (thread.isGroup && side == HTSenderCustomer) side = HTSenderUnknown;
        for (NSString *n in HTFindPhones(text)) {
            HTSender old = [found[n] integerValue];
            if (old == HTSenderProfile) continue;
            // Biết bên nào rồi thì không để "không rõ" ghi đè; số mình từng gửi thì luôn tính là của mình.
            if (!found[n] || old == HTSenderUnknown || side == HTSenderMe) found[n] = @(side == HTSenderUnknown ? old : side);
        }
    };
    NSString *customer = [thread.key hasPrefix:@"zalo:"] ? [thread.key substringFromIndex:5] : nil;
    for (UIView *row in HTVisibleRows(list)) {
        // Đọc thẳng tin nhắn nếu được: đủ chữ và biết chắc người gửi.
        NSString *sender = nil, *message = [HTThread messageInCell:row sender:&sender];
        if (message.length) add(message, !sender || thread.isGroup ? HTSenderUnknown : [sender isEqualToString:customer] ? HTSenderCustomer : HTSenderMe);
        HTWalk(row, list, &budget, ^(NSString *text, UIView *view) { add(text, HTSide(view, list)); });
    }
    if (found.count) HTResults()[HTSlot(thread)] = found;
}

+ (NSArray<HTFoundPhone *> *)phonesIn:(HTThread *)thread {
    if (!thread) return @[];
    NSDictionary<NSString *, NSNumber *> *found = HTResults()[HTSlot(thread)];
    NSMutableArray *out = [NSMutableArray array];
    for (NSNumber *side in @[@(HTSenderProfile), @(HTSenderCustomer), @(HTSenderUnknown), @(HTSenderMe)])
        for (NSString *n in [found.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
            if (![found[n] isEqual:side]) continue;
            HTFoundPhone *p = [HTFoundPhone new];
            p.number = n;
            p.sender = side.integerValue;
            [out addObject:p];
        }
    return out;
}

+ (void)scanHistory:(HTThread *)thread done:(void (^)(void))done {
    static NSMutableDictionary<NSString *, NSDate *> *last;
    static NSMutableDictionary<NSString *, NSMutableArray *> *waiting; // đang quét dở: chờ chung kết quả
    if (!last) { last = [NSMutableDictionary dictionary]; waiting = [NSMutableDictionary dictionary]; }
    NSString *slot = HTSlot(thread);
    if (waiting[slot]) { if (done) [waiting[slot] addObject:[done copy]]; return; }
    if (last[slot] && -last[slot].timeIntervalSinceNow < 60) { if (done) done(); return; }
    waiting[slot] = done ? [NSMutableArray arrayWithObject:[done copy]] : [NSMutableArray array];
    [HTHistory scan:thread done:^(NSDictionary<NSString *, NSNumber *> *numbers) {
        NSMutableDictionary *found = HTResults()[slot] ?: [NSMutableDictionary dictionary];
        for (NSString *n in numbers) found[n] = @(HTMergeSender(found[n], numbers[n].integerValue));
        if (found.count) HTResults()[slot] = found;
        last[slot] = [NSDate date];
        NSArray *blocks = waiting[slot];
        [waiting removeObjectForKey:slot];
        for (void (^b)(void) in blocks) b();
    }];
}

+ (void)stop { gRun++; }

+ (void)scanOlder:(HTThread *)thread scene:(UIWindowScene *)scene
         progress:(void (^)(NSInteger))progress done:(void (^)(BOOL))done {
    NSUInteger run = ++gRun;
    UIScrollView *list = HTMessageList(scene);
    if (!list) { done(NO); return; }
    BOOL (^hasCustomerPhone)(void) = ^BOOL { for (HTFoundPhone *p in [self phonesIn:thread]) if (p.sender == HTSenderCustomer) return YES;
        return NO;
    };
    BOOL already = hasCustomerPhone();
    NSUInteger before = [self phonesIn:thread].count;
    // Danh sách lật ngược (tin mới ở gốc tọa độ) thì tin cũ nằm về phía offset tăng.
    BOOL flipped = list.transform.d < 0;
    CGFloat height = list.contentSize.height, fromEnd = height - list.contentOffset.y, start = list.contentOffset.y;
    __block NSInteger page = 0, idle = 0;
    [NSTimer scheduledTimerWithTimeInterval:0.3 repeats:YES block:^(NSTimer *timer) {
        [self scanVisible:thread scene:scene];
        BOOL found = already ? [self phonesIn:thread].count > before : hasCustomerPhone();
        CGFloat lo = -list.adjustedContentInset.top;
        CGFloat hi = MAX(lo, list.contentSize.height + list.adjustedContentInset.bottom - list.bounds.size.height);
        CGFloat y = list.contentOffset.y, step = list.bounds.size.height * 0.8;
        CGFloat next = MIN(MAX(flipped ? y + step : y - step, lo), hi);
        idle = fabs(next - y) < 1 ? idle + 1 : 0; // tới đầu: chờ xem Zalo có tải thêm tin cũ không
        BOOL over = found || run != gRun || !list.window || page >= 60 || idle > 8;
        if (!over) {
            if (!idle) {
                [list setContentOffset:CGPointMake(list.contentOffset.x, next) animated:NO];
                progress(++page);
            }
            return;
        }
        [timer invalidate];
        if (list.window) {
            // Tin cũ được chèn ở phía trên thì phải tính từ cuối danh sách mới về đúng chỗ.
            CGFloat back = flipped ? start : list.contentSize.height - fromEnd;
            [list setContentOffset:CGPointMake(list.contentOffset.x, MIN(MAX(back, lo), hi)) animated:NO];
        }
        done(found);
    }];
}

+ (NSString *)diagnosticsInScene:(UIWindowScene *)scene {
    UIScrollView *list = HTMessageList(scene);
    if (!list) return @"Danh sách tin: KHÔNG thấy\n";
    NSCountedSet *classes = [NSCountedSet set];
    __block NSUInteger texts = 0, phones = 0;
    NSUInteger direct = 0;
    int budget = 4000;
    for (UIView *row in HTVisibleRows(list))
        HTWalk(row, list, &budget, ^(NSString *text, UIView *view) {
            texts++;
            phones += HTFindPhones(text).count;
            [classes addObject:[NSString stringWithFormat:@"%@/%ld", NSStringFromClass(view.class), (long)HTSide(view, list)]];
        });
    for (UIView *row in HTVisibleRows(list)) direct += [HTThread messageInCell:row sender:nil].length > 0;
    NSMutableString *s = [NSMutableString stringWithFormat:@"Danh sách tin: %@%@, %lu đoạn chữ, %lu lần thấy SĐT, đọc thẳng %lu tin\n", NSStringFromClass(list.class),
                          list.transform.d < 0 ? @" (lật)" : @"", (unsigned long)texts, (unsigned long)phones, (unsigned long)direct];
    for (NSString *c in classes) [s appendFormat:@"  %@ x%lu\n", c, (unsigned long)[classes countForObject:c]];
    return s;
}

@end
