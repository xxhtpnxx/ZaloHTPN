#import "HTUI.h"

static NSString *const kSkippedKey = @"ZaloHTPN.skipped";
static NSString *const kShowGroupsKey = @"ZaloHTPN.showGroups";

NSDictionary<NSString *, NSString *> *HTSkippedChats(void) {
    return [NSUserDefaults.standardUserDefaults dictionaryForKey:kSkippedKey] ?: @{};
}

void HTSetSkipped(NSString *key, NSString *title) {
    if (!key.length) return;
    NSMutableDictionary *d = [HTSkippedChats() mutableCopy];
    d[key] = title;
    [NSUserDefaults.standardUserDefaults setObject:d forKey:kSkippedKey];
}

BOOL HTHidesGroups(void) { return ![NSUserDefaults.standardUserDefaults boolForKey:kShowGroupsKey]; }
void HTSetHidesGroups(BOOL hides) { [NSUserDefaults.standardUserDefaults setBool:!hides forKey:kShowGroupsKey]; }

BOOL HTIsSkipped(HTThread *t) {
    if (!t) return NO;
    // Chat hỏi mua trên Marketplace có tên dạng "Người mua · Món hàng", có thể bị tính là nhóm nhưng vẫn là khách.
    if (t.isGroup && HTHidesGroups() && ![t.title containsString:@" · "]) return YES;
    return t.key.length && HTSkippedChats()[t.key] != nil;
}

@implementation HTSkippedViewController {
    NSArray<NSString *> *_keys;
}

- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Không phải khách";
    self.tableView.backgroundColor = HTBackground(YES);
    NSDictionary *all = HTSkippedChats();
    _keys = [all.allKeys sortedArrayUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
        return [all[a] localizedCaseInsensitiveCompare:all[b]];
    }];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return _keys.count; }

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return _keys.count ? @"Các chat này không hiện nút. Chạm vào một chat để hiện nút trở lại."
                       : @"Chưa có chat nào. Trong một chat chưa lưu, bấm nút rồi chọn Không phải khách.";
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"c"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"c"];
    UIListContentConfiguration *cfg = UIListContentConfiguration.valueCellConfiguration;
    cfg.text = HTSkippedChats()[_keys[indexPath.row]];
    cfg.secondaryText = @"Hiện lại";
    cfg.secondaryTextProperties.color = HTAccent();
    cell.contentConfiguration = cfg;
    cell.backgroundColor = HTCard();
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    HTSetSkipped(_keys[indexPath.row], nil);
    NSMutableArray *left = [_keys mutableCopy];
    [left removeObjectAtIndex:indexPath.row];
    _keys = left;
    [tableView reloadData];
}

@end
