#import "HTUI.h"
#import "HTParser.h"
#import "HTPhoneScan.h"
#import <Photos/Photos.h>
#import <PhotosUI/PhotosUI.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

@interface HTEditViewController () <PHPickerViewControllerDelegate, UIImagePickerControllerDelegate, UINavigationControllerDelegate>
@end

static NSString *HTClean(NSString *s) {
    return [s ?: @"" stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}

@implementation HTEditViewController {
    HTCustomer *_customer;
    int64_t _labelID;
    NSArray<NSString *> *_photos; // đang sửa, chưa chắc đã lưu
    NSInteger _loading;           // số lượt nhập ảnh chưa xong
    NSInteger _pasted;            // changeCount của clipboard ở lần dán gần nhất
    HTPhotoPager *_pager;
    NSLayoutConstraint *_pagerHeight;
    NSString *_avatar;            // đang sửa, chưa chắc đã lưu
    UIButton *_avatarButton;
    HTChipBar *_chips;
    UITextField *_name;
    UITextField *_phone;
    UITextView *_address;
    UITextView *_note;
    NSArray<NSArray<UITableViewCell *> *> *_sections;
    UITableViewCell *_copyCell, *_pasteCell, *_deleteCell, *_threadCell, *_unlinkCell;
    NSArray<UITableViewCell *> *_photoRows, *_infoRows, *_labelRows, *_addressRows, *_noteRows, *_headRows, *_phoneCells;
    UITableViewCell *_phoneCell, *_scanCell;
    NSArray<HTFoundPhone *> *_found;
    BOOL _scanning, _quiet;
    NSString *_autoPhone; // số vừa tự điền, để ghi chú dưới ô
    BOOL _unlink;
    UITableViewCell *_dueCell, *_pinCell;
    BOOL _stale; // bảng cần dựng lại khi gõ xong
}

- (instancetype)initWithCustomer:(HTCustomer *)customer {
    if ((self = [super initWithStyle:UITableViewStyleInsetGrouped])) {
        _customer = customer;
        _labelID = [HTStore.shared labelWithID:customer.labelID].rowID;
        _photos = customer.photos;
        _pasted = -1;
        _avatar = customer.avatar;
        self.title = customer.rowID ? @"Thẻ khách" : @"Khách mới";
        [self buildFields];
    }
    return self;
}

- (UITableViewCell *)cellWithView:(UIView *)view height:(CGFloat)height inset:(CGFloat)inset {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    view.translatesAutoresizingMaskIntoConstraints = NO;
    [cell.contentView addSubview:view];
    UIView *c = cell.contentView;
    NSLayoutConstraint *h = [view.heightAnchor constraintGreaterThanOrEqualToConstant:height];
    h.priority = 999;
    [NSLayoutConstraint activateConstraints:@[
        [view.topAnchor constraintEqualToAnchor:c.topAnchor],
        [view.bottomAnchor constraintEqualToAnchor:c.bottomAnchor],
        [view.leadingAnchor constraintEqualToAnchor:c.leadingAnchor constant:inset],
        [view.trailingAnchor constraintEqualToAnchor:c.trailingAnchor constant:-inset],
        h,
    ]];
    return cell;
}

- (UITableViewCell *)actionCell:(NSString *)title symbol:(NSString *)symbol color:(UIColor *)color {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    UIListContentConfiguration *cfg = UIListContentConfiguration.cellConfiguration;
    cfg.text = title;
    cfg.textProperties.color = color;
    cfg.image = [UIImage systemImageNamed:symbol];
    cfg.imageProperties.tintColor = color;
    cell.contentConfiguration = cfg;
    return cell;
}

- (UITextField *)field:(NSString *)placeholder text:(NSString *)text {
    UITextField *f = [UITextField new];
    f.placeholder = placeholder;
    f.text = text;
    f.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    f.clearButtonMode = UITextFieldViewModeWhileEditing;
    f.autocorrectionType = UITextAutocorrectionTypeNo;
    return f;
}

- (UITextView *)textView:(NSString *)text label:(NSString *)label {
    UITextView *v = [UITextView new];
    v.text = text;
    v.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    v.backgroundColor = UIColor.clearColor;
    v.textContainer.lineFragmentPadding = 0;
    v.accessibilityLabel = label;
    return v;
}

- (void)buildFields {
    _name = [self field:@"Tên khách" text:_customer.name];
    _name.autocapitalizationType = UITextAutocapitalizationTypeWords;
    _phone = [self field:@"Số điện thoại" text:_customer.phone];
    _phone.keyboardType = UIKeyboardTypePhonePad;
    _address = [self textView:_customer.address label:@"Địa chỉ"];
    _note = [self textView:_customer.note label:@"Ghi chú"];

    __weak typeof(self) weakSelf = self;
    _pager = [HTPhotoPager new];
    _pager.clipsToBounds = YES;
    _pager.layer.cornerRadius = 10;
    _pager.layer.maskedCorners = kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner;
    _pager.photos = _photos;
    _pager.onTap = ^(NSInteger i) { [weakSelf viewPhoto:i]; };
    _pager.onPaste = ^(NSArray *items) { [weakSelf addPasted:items]; };
    _chips = [HTChipBar new];
    _chips.host = self;
    _chips.selectedID = _labelID;
    _chips.onPick = ^(int64_t labelID) { [weakSelf pickLabel:labelID]; };

    UIColor *tint = HTAccent();
    _pasteCell = [self actionCell:@"Điền từ tin nhắn đã copy" symbol:@"doc.on.clipboard" color:tint];
    _copyCell = [self actionCell:@"Copy thông tin giao hàng" symbol:@"doc.on.doc" color:tint];
    _deleteCell = [self actionCell:@"Xóa khách này" symbol:@"trash" color:UIColor.systemRedColor];

    _threadCell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    _threadCell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    _unlinkCell = [self actionCell:@"Gỡ đoạn chat khỏi thẻ" symbol:@"link" color:UIColor.systemRedColor];

    // Lần đầu mở, UITextView chưa có chiều rộng nên để chiều cao tối thiểu, sau đó tự giãn theo chữ.
    _address.scrollEnabled = _note.scrollEnabled = NO;
    _address.delegate = _note.delegate = (id)self;
    [self updateThreadCell];
}

- (NSArray<NSArray<UITableViewCell *> *> *)buildSections {
    if (!_photoRows) {
        _headRows = @[[self cellWithView:[self headRow] height:92 inset:16]];
        _pagerHeight = [_pager.heightAnchor constraintEqualToConstant:_photos.count ? 300 : 120];
        _pagerHeight.priority = 999;
        _pagerHeight.active = YES;
        _photoRows = @[[self cellWithView:_pager height:100 inset:0], [self cellWithView:[self photoButtons] height:56 inset:12]];
        _phoneCell = [self cellWithView:[self phoneRow] height:48 inset:16];
        _labelRows = @[[self cellWithView:_chips height:HTChipBarHeight inset:0]];
        _addressRows = @[[self cellWithView:_address height:60 inset:16]];
        _noteRows = @[[self cellWithView:_note height:90 inset:16]];
    }
    _infoRows = [@[_phoneCell] arrayByAddingObjectsFromArray:_phoneCells ?: @[]];
    if (_scanCell) _infoRows = [_infoRows arrayByAddingObject:_scanCell];
    NSMutableArray *sections = [@[_headRows, _labelRows, _infoRows, _noteRows, _addressRows, _photoRows, @[_pasteCell, _copyCell]] mutableCopy];
    if ([self hasThread]) {
        [sections insertObject:@[_threadCell] atIndex:1];
        [sections addObject:@[_unlinkCell]];
    }
    if (_customer.rowID) {
        if (!_dueCell) {
            _dueCell = [self actionCell:@"" symbol:@"bell" color:UIColor.labelColor];
            _pinCell = [self actionCell:@"" symbol:@"pin" color:UIColor.labelColor];
            [self showExtras];
        }
        [sections insertObject:@[_dueCell, _pinCell] atIndex:[sections indexOfObjectIdenticalTo:_noteRows] + 1];
        [sections addObject:@[_deleteCell]];
    }
    return sections;
}

/// Lịch hẹn và ghim, đổi là lưu ngay, không chờ bấm Lưu.
- (void)showExtras {
    UIListContentConfiguration *due = UIListContentConfiguration.subtitleCellConfiguration;
    BOOL set = _customer.dueAt != nil;
    due.text = set ? HTDueWhen(_customer.dueAt) : @"Đặt lịch nhắc";
    due.secondaryText = set ? _customer.dueText : nil;
    due.textProperties.color = set ? UIColor.labelColor : HTAccent();
    due.image = [UIImage systemImageNamed:set ? @"bell.fill" : @"bell"];
    due.imageProperties.tintColor = set ? UIColor.systemOrangeColor : HTAccent();
    _dueCell.contentConfiguration = due;
    UIListContentConfiguration *pin = UIListContentConfiguration.cellConfiguration;
    pin.text = @"Ghim lên đầu danh sách";
    pin.image = [UIImage systemImageNamed:_customer.pinned ? @"pin.fill" : @"pin"];
    pin.imageProperties.tintColor = _customer.pinned ? UIColor.systemOrangeColor : HTAccent();
    _pinCell.contentConfiguration = pin;
    _pinCell.accessoryType = _customer.pinned ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
}

- (UIView *)headRow {
    _avatarButton = [UIButton buttonWithType:UIButtonTypeCustom];
    _avatarButton.clipsToBounds = YES;
    _avatarButton.layer.cornerRadius = 36;
    _avatarButton.backgroundColor = UIColor.tertiarySystemFillColor;
    _avatarButton.tintColor = HTSecondary();
    _avatarButton.accessibilityLabel = @"Ảnh đại diện";
    [_avatarButton addTarget:self action:@selector(tapAvatar) forControlEvents:UIControlEventTouchUpInside];
    [NSLayoutConstraint activateConstraints:@[[_avatarButton.widthAnchor constraintEqualToConstant:72], [_avatarButton.heightAnchor constraintEqualToConstant:72]]];
    _name.font = [UIFont systemFontOfSize:20 weight:UIFontWeightSemibold];
    [_name.heightAnchor constraintEqualToConstant:44].active = YES;
    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[_avatarButton, _name]];
    row.spacing = 14;
    row.alignment = UIStackViewAlignmentCenter;
    [self showAvatar];
    return row;
}

- (void)showAvatar {
    UIImage *none = [UIImage systemImageNamed:@"person.fill" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:28]];
    _avatarButton.imageView.contentMode = UIViewContentModeCenter;
    [_avatarButton setImage:none forState:UIControlStateNormal];
    if (!_avatar.length) return;
    NSString *file = _avatar;
    __weak typeof(self) weakSelf = self;
    HTPhotoLoad(file, 260, ^(UIImage *image) {
        typeof(self) me = weakSelf;
        if (!image || !me || ![me->_avatar isEqualToString:file]) return;
        // Cỡ ảnh theo điểm bằng đúng nút, cắt vuông giữa ảnh.
        UIImage *fit = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(72, 72)] imageWithActions:^(UIGraphicsImageRendererContext *c) {
            CGFloat k = MAX(72 / image.size.width, 72 / image.size.height);
            CGSize s = CGSizeMake(image.size.width * k, image.size.height * k);
            [image drawInRect:CGRectMake((72 - s.width) / 2, (72 - s.height) / 2, s.width, s.height)];
        }];
        [me->_avatarButton setImage:[fit imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal] forState:UIControlStateNormal];
    });
}

- (void)setChatAvatar:(UIImage *)chatAvatar {
    _chatAvatar = chatAvatar;
    if (chatAvatar && !_avatar.length) [self useChatAvatar];
}

- (void)useChatAvatar {
    NSError *error;
    NSString *file = HTPhotoImport(self.chatAvatar, &error);
    if (!file) return;
    _avatar = file;
    [self showAvatar];
}

- (void)tapAvatar {
    [self.view endEditing:YES];
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Ảnh đại diện"
        message:self.chatAvatar ? nil : @"Muốn lấy ảnh đang dùng trên Zalo, bạn mở chat với khách rồi bấm nút nổi."
        preferredStyle:UIAlertControllerStyleActionSheet];
    if (_avatar.length) [a addAction:[UIAlertAction actionWithTitle:@"Xem ảnh" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        HTPhotoViewer *v = [[HTPhotoViewer alloc] initWithPhotos:@[self->_avatar] index:0];
        v.onDelete = ^(NSString *file) { self->_avatar = @""; [self showAvatar]; };
        [self presentViewController:v animated:YES completion:nil];
    }]];
    if (self.chatAvatar) [a addAction:[UIAlertAction actionWithTitle:@"Lấy lại ảnh từ Zalo" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        [self useChatAvatar];
    }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Đóng" style:UIAlertActionStyleCancel handler:nil]];
    a.popoverPresentationController.sourceView = _avatarButton;
    [self presentViewController:a animated:YES completion:nil];
}

- (UIView *)phoneRow {
    UIButton *call = [UIButton buttonWithType:UIButtonTypeSystem];
    [call setImage:[UIImage systemImageNamed:@"phone.fill"] forState:UIControlStateNormal];
    call.accessibilityLabel = @"Gọi điện";
    [call addTarget:self action:@selector(call) forControlEvents:UIControlEventTouchUpInside];
    [call.widthAnchor constraintEqualToConstant:44].active = YES;
    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[_phone, call]];
    row.spacing = 8;
    return row;
}

- (UIView *)photoButtons {
    UIStackView *row = [UIStackView new];
    row.distribution = UIStackViewDistributionFillEqually;
    row.spacing = 8;
    row.layoutMarginsRelativeArrangement = YES;
    row.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(8, 0, 8, 0);
    NSArray *items = @[@[@"Chụp", @"camera", @"takePhoto"], @[@"Thư viện", @"photo.on.rectangle", @"pickPhotos"], @[@"Dán ảnh", @"doc.on.clipboard", @"pastePhoto"]];
    for (NSArray *i in items) {
        UIButtonConfiguration *cfg = UIButtonConfiguration.tintedButtonConfiguration;
        cfg.image = [UIImage systemImageNamed:i[1]];
        cfg.imagePadding = 5;
        cfg.contentInsets = NSDirectionalEdgeInsetsMake(8, 4, 8, 4);
        cfg.attributedTitle = [[NSAttributedString alloc] initWithString:i[0] attributes:@{NSFontAttributeName: [UIFont systemFontOfSize:14 weight:UIFontWeightMedium]}];
        cfg.preferredSymbolConfigurationForImage = [UIImageSymbolConfiguration configurationWithPointSize:14];
        UIButton *b = [UIButton buttonWithConfiguration:cfg primaryAction:nil];
        [b addTarget:self action:NSSelectorFromString(i[2]) forControlEvents:UIControlEventTouchUpInside];
        [row addArrangedSubview:b];
    }
    return row;
}

- (void)pickLabel:(int64_t)labelID { _labelID = labelID; }

#pragma mark - SĐT trong tin nhắn

- (void)setPhoneSource:(HTThread *)phoneSource {
    _phoneSource = phoneSource;
    if (!self.chatAvatar) { // ảnh chưa tải xong lúc mở thẻ
        __weak typeof(self) weakSelf = self;
        [phoneSource whenAvatarReady:^(UIImage *image) { weakSelf.chatAvatar = image; }];
    }
    [self refreshFound];
    __weak typeof(self) weakSelf = self;
    // Thẻ đã có SĐT thì khỏi đọc kho tin nhắn; vẫn còn dòng quét bằng tay.
    if (phoneSource && !_customer.phone.length) [HTPhoneScan scanHistory:phoneSource done:^{ [weakSelf historyDone]; }];
}

/// Kho tin nhắn không có số nào thì tự cuộn tìm ngầm phía sau thẻ, mỗi đoạn chat một lần cho tới khi mở lại app.
- (void)historyDone {
    [self refreshFound];
    static NSMutableSet *tried;
    if (!tried) tried = [NSMutableSet set];
    NSString *slot = self.phoneSource.key.length ? self.phoneSource.key : self.phoneSource.title;
    if (_scanning || _found.count || HTClean(_phone.text).length || [tried containsObject:slot]) return;
    [tried addObject:slot];
    __weak typeof(self) weakSelf = self;
    // Chờ thẻ mở hẳn, vì quét cần biết màn hình chat phía sau.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        typeof(self) me = weakSelf;
        if (!me.viewIfLoaded.window || me->_scanning) return;
        me->_quiet = YES;
        [me toggleScan];
    });
}

- (void)refreshFound {
    NSArray *all = [HTPhoneScan phonesIn:self.phoneSource];
    _found = [all subarrayWithRange:NSMakeRange(0, MIN(all.count, 8u))]; // cả lịch sử chat có thể có rất nhiều số
    NSMutableArray<HTFoundPhone *> *customer = [NSMutableArray array];
    // Số trong hồ sơ Zalo chắc chắn hơn số nhắn trong chat.
    if (_found.firstObject.sender == HTSenderProfile) [customer addObject:_found.firstObject];
    else for (HTFoundPhone *p in _found) if (p.sender == HTSenderCustomer) [customer addObject:p];
    if (customer.count == 1 && !_phone.isFirstResponder && !HTClean(_phone.text).length) {
        _phone.text = customer[0].number;
        _autoPhone = customer[0].number;
    }
    [self showFound];
}

- (void)showFound {
    NSMutableArray *cells = [NSMutableArray array];
    for (HTFoundPhone *p in _found) {
        UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
        UIListContentConfiguration *cfg = UIListContentConfiguration.subtitleCellConfiguration;
        BOOL used = [HTFindPhones(_phone.text ?: @"") containsObject:p.number];
        cfg.text = p.number;
        cfg.secondaryText = p.sender == HTSenderProfile ? (used ? @"Lấy từ hồ sơ Zalo, kiểm tra rồi Lưu" : @"Trong hồ sơ Zalo") : used && [p.number isEqualToString:_autoPhone] ? @"Tự nhận từ tin nhắn khách gửi, kiểm tra rồi Lưu"
            : p.sender == HTSenderCustomer ? @"Khách gửi trong chat" : p.sender == HTSenderMe ? @"Bạn gửi trong chat" : @"Thấy trong chat";
        cfg.secondaryTextProperties.color = HTSecondary();
        cfg.image = [UIImage systemImageNamed:@"text.bubble"];
        cell.contentConfiguration = cfg;
        cell.accessoryType = used ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
        [cells addObject:cell];
    }
    _phoneCells = cells;
    _scanCell = self.phoneSource ? [self actionCell:_scanning ? @"Đang quét tin cũ… chạm để dừng" : @"Quét SĐT trong tin nhắn cũ hơn"
                                             symbol:_scanning ? @"stop.circle" : @"text.magnifyingglass" color:HTAccent()] : nil;
    [self rebuildSections];
}

- (void)useFound:(HTFoundPhone *)p {
    NSString *current = HTClean(_phone.text);
    if ([HTFindPhones(current) containsObject:p.number]) return;
    if (!current.length) {
        _phone.text = p.number;
        [self showFound];
        return;
    }
    UIAlertController *a = [UIAlertController alertControllerWithTitle:p.number message:[@"Thẻ đang có số " stringByAppendingString:current]
                                                       preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"Thay số đang có" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        self->_phone.text = p.number;
        [self showFound];
    }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Thêm vào ghi chú" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        NSString *note = HTClean(self->_note.text), *line = [@"SĐT khác: " stringByAppendingString:p.number];
        if (![note containsString:p.number]) self->_note.text = note.length ? [NSString stringWithFormat:@"%@\n%@", note, line] : line;
    }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}

- (void)toggleScan {
    if (_scanning) { [HTPhoneScan stop]; return; }
    if (!_quiet) [self.view endEditing:YES];
    _scanning = YES;
    [self showFound];
    __weak typeof(self) weakSelf = self;
    [HTPhoneScan scanOlder:self.phoneSource scene:self.view.window.windowScene progress:^(NSInteger page) {} done:^(BOOL found) {
        typeof(self) me = weakSelf;
        if (!me) return;
        me->_scanning = NO;
        [me refreshFound];
        BOOL quiet = me->_quiet;
        me->_quiet = NO;
        if (!found && !quiet && me.viewIfLoaded.window && !me.presentedViewController) HTShowError(me, @"Không thấy thêm SĐT nào trong phần tin nhắn đã quét.", nil);
    }];
}

#pragma mark - Đoạn chat

- (BOOL)hasThread {
    return !_unlink && (self.thread || _customer.threadKey.length || _customer.threadTitle.length);
}

- (void)setThread:(HTThread *)thread {
    _thread = thread;
    [self updateThreadCell];
}

- (void)updateThreadCell {
    UIListContentConfiguration *cfg = UIListContentConfiguration.subtitleCellConfiguration;
    NSString *title = self.thread.title.length ? self.thread.title : _customer.threadTitle;
    cfg.text = title.length ? title : @"Đoạn chat đang mở";
    BOOL linked = self.thread ? [self.thread.key isEqualToString:_customer.threadKey] && [self.thread.title isEqualToString:_customer.threadTitle] : YES;
    cfg.secondaryText = linked ? @"Chạm để mở cuộc trò chuyện" : @"Bấm Lưu để gắn với thẻ này";
    cfg.secondaryTextProperties.color = HTSecondary();
    cfg.image = [UIImage systemImageNamed:@"bubble.left.and.bubble.right"];
    _threadCell.contentConfiguration = cfg;
    [self rebuildSections];
}

/// Dựng lại bảng làm đóng bàn phím, nên khi đang gõ thì chờ gõ xong.
- (BOOL)typing {
    return _name.isFirstResponder || _phone.isFirstResponder || _address.isFirstResponder || _note.isFirstResponder;
}

- (void)endedEditing {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self->_stale && ![self typing]) [self rebuildSections];
    });
}

- (void)rebuildSections {
    _stale = self.isViewLoaded && [self typing];
    if (_stale) return;
    _sections = [self buildSections];
    if (self.isViewLoaded) [self.tableView reloadData];
}

#pragma mark - Ảnh

- (void)setPhotoList:(NSArray<NSString *> *)photos {
    _photos = photos;
    _pager.photos = photos;
    CGFloat height = photos.count ? 300 : 120;
    if (_pagerHeight.constant != height) {
        _pagerHeight.constant = height;
        [UIView performWithoutAnimation:^{ [self.tableView performBatchUpdates:nil completion:nil]; }];
        [self.view layoutIfNeeded];
    }
}

- (void)viewPhoto:(NSInteger)index {
    [self.view endEditing:YES];
    HTPhotoViewer *v = [[HTPhotoViewer alloc] initWithPhotos:_photos index:index];
    __weak typeof(self) weakSelf = self;
    v.onDelete = ^(NSString *file) { [weakSelf removePhoto:file]; };
    [self presentViewController:v animated:YES completion:nil];
}

- (void)removePhoto:(NSString *)file {
    NSMutableArray *left = [_photos mutableCopy];
    [left removeObject:file];
    [self setPhotoList:left];
}

/// Mỗi phần tử là NSData, UIImage, hoặc NSError nếu không lấy được.
- (void)importPhotos:(NSArray *)items {
    _loading++;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSMutableArray *files = [NSMutableArray array];
        NSError *lastError = nil;
        for (id item in items) {
            @autoreleasepool {
                NSError *error = nil;
                NSString *f = HTPhotoImport(item, &error);
                if (f) [files addObject:f];
                else lastError = error;
            }
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            self->_loading--;
            NSInteger first = self->_photos.count;
            if (files.count) {
                [self setPhotoList:[self->_photos arrayByAddingObjectsFromArray:files]];
                [self->_pager scrollTo:first];
            }
            if (files.count < items.count)
                HTShowError(self, [NSString stringWithFormat:@"%lu ảnh không thêm được", (unsigned long)(items.count - files.count)], lastError);
        });
    });
}

- (void)pickPhotos {
    // Kèm thư viện để có mã ảnh, dùng cho cách lấy dự phòng cuối cùng bên dưới.
    PHPickerConfiguration *cfg = [[PHPickerConfiguration alloc] initWithPhotoLibrary:PHPhotoLibrary.sharedPhotoLibrary];
    cfg.selectionLimit = 20;
    cfg.filter = PHPickerFilter.imagesFilter;
    PHPickerViewController *p = [[PHPickerViewController alloc] initWithConfiguration:cfg];
    p.delegate = self;
    [self presentViewController:p animated:YES completion:nil];
}

/// Lấy ảnh theo từng cách, cách này hỏng thì sang cách kế: file gốc → dữ liệu → UIImage → thư viện ảnh.
/// done nhận NSData, UIImage hoặc NSError, trên thread bất kỳ.
static void HTLoadPicked(PHPickerResult *r, void (^done)(id item)) {
    NSItemProvider *p = r.itemProvider;
    NSString *type = UTTypeImage.identifier;
    for (NSString *t in p.registeredTypeIdentifiers)
        if ([[UTType typeWithIdentifier:t] conformsToType:UTTypeImage]) { type = t; break; }

    void (^fromLibrary)(NSError *) = ^(NSError *why) {
        NSError *fail = why ?: [NSError errorWithDomain:@"ZaloHTPN" code:3 userInfo:@{NSLocalizedDescriptionKey: @"Thư viện ảnh không trả về dữ liệu"}];
        PHAuthorizationStatus s = [PHPhotoLibrary authorizationStatusForAccessLevel:PHAccessLevelReadWrite];
        PHAsset *asset = r.assetIdentifier && (s == PHAuthorizationStatusAuthorized || s == PHAuthorizationStatusLimited)
            ? [PHAsset fetchAssetsWithLocalIdentifiers:@[r.assetIdentifier] options:nil].firstObject : nil;
        if (!asset) { done(fail); return; }
        PHImageRequestOptions *o = [PHImageRequestOptions new];
        o.networkAccessAllowed = YES;
        o.deliveryMode = PHImageRequestOptionsDeliveryModeHighQualityFormat;
        [PHImageManager.defaultManager requestImageDataAndOrientationForAsset:asset options:o
            resultHandler:^(NSData *data, NSString *uti, CGImagePropertyOrientation orientation, NSDictionary *info) {
                done(data.length ? data : (info[PHImageErrorKey] ?: fail));
            }];
    };
    void (^asObject)(NSError *) = ^(NSError *why) {
        if (![p canLoadObjectOfClass:UIImage.class]) { fromLibrary(why); return; }
        [p loadObjectOfClass:UIImage.class completionHandler:^(id<NSItemProviderReading> object, NSError *e) {
            if ([(id)object isKindOfClass:UIImage.class]) done(object);
            else fromLibrary(e ?: why);
        }];
    };
    [p loadFileRepresentationForTypeIdentifier:type completionHandler:^(NSURL *url, NSError *fileError) {
        // File tạm bị xóa ngay khi block này kết thúc nên phải đọc hết tại đây.
        NSData *file = url ? [NSData dataWithContentsOfURL:url] : nil;
        if (file.length) { done(file); return; }
        [p loadDataRepresentationForTypeIdentifier:type completionHandler:^(NSData *data, NSError *dataError) {
            if (data.length) done(data);
            else asObject(dataError ?: fileError);
        }];
    }];
}

- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    [picker dismissViewControllerAnimated:YES completion:nil];
    if (!results.count) return;
    _loading++;
    NSMutableArray *items = [NSMutableArray array];
    for (NSUInteger i = 0; i < results.count; i++) [items addObject:NSNull.null];
    dispatch_group_t group = dispatch_group_create();
    [results enumerateObjectsUsingBlock:^(PHPickerResult *r, NSUInteger i, BOOL *stop) {
        dispatch_group_enter(group);
        HTLoadPicked(r, ^(id item) {
            dispatch_async(dispatch_get_main_queue(), ^{
                items[i] = item;
                dispatch_group_leave(group);
            });
        });
    }];
    dispatch_group_notify(group, dispatch_get_main_queue(), ^{
        self->_loading--;
        [self importPhotos:items];
    });
}

- (void)takePhoto {
    // Thiếu khóa này trong Info.plist thì mở camera sẽ làm văng app.
    if (![UIImagePickerController isSourceTypeAvailable:UIImagePickerControllerSourceTypeCamera] ||
        !NSBundle.mainBundle.infoDictionary[@"NSCameraUsageDescription"]) {
        HTShowError(self, @"Không mở được camera", nil);
        return;
    }
    UIImagePickerController *p = [UIImagePickerController new];
    p.sourceType = UIImagePickerControllerSourceTypeCamera;
    p.delegate = self;
    [self presentViewController:p animated:YES completion:nil];
}

- (void)imagePickerController:(UIImagePickerController *)picker didFinishPickingMediaWithInfo:(NSDictionary<UIImagePickerControllerInfoKey, id> *)info {
    [picker dismissViewControllerAnimated:YES completion:nil];
    UIImage *image = info[UIImagePickerControllerOriginalImage];
    if (image) [self importPhotos:@[image]];
}

- (void)pastePhoto {
    // Clipboard có ảnh mới thì dán luôn; ảnh đã dán rồi hoặc chưa có gì thì mở bàn phím để chọn trong CopyHTPN.
    UIPasteboard *pb = UIPasteboard.generalPasteboard;
    NSArray *items = pb.hasImages && pb.changeCount != _pasted ? HTPasteboardImages() : @[];
    if (items.count) [self addPasted:items];
    else [_pager beginPaste];
}

- (void)addPasted:(NSArray *)items {
    _pasted = UIPasteboard.generalPasteboard.changeCount;
    [self importPhotos:items];
}

#pragma mark - Vòng đời

- (void)viewDidLoad {
    [super viewDidLoad];
    self.tableView.backgroundColor = HTBackground(YES);
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeInteractive;
    NSNotificationCenter *nc = NSNotificationCenter.defaultCenter;
    [nc addObserver:self selector:@selector(endedEditing) name:UITextFieldTextDidEndEditingNotification object:nil];
    [nc addObserver:self selector:@selector(endedEditing) name:UITextViewTextDidEndEditingNotification object:nil];
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Hủy" style:UIBarButtonItemStylePlain
                                                                            target:self action:@selector(cancel)];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Lưu" style:UIBarButtonItemStyleDone
                                                                             target:self action:@selector(save)];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    // Không cho vuốt đóng khi đang sửa, tránh mất nội dung chưa lưu.
    self.navigationController.modalInPresentation = YES;
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (!self.startsWithNote) return;
    self.startsWithNote = NO;
    NSUInteger section = [_sections indexOfObjectIdenticalTo:_noteRows];
    if (section == NSNotFound) return;
    [self.tableView scrollToRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:section] atScrollPosition:UITableViewScrollPositionMiddle animated:NO];
    [self.tableView layoutIfNeeded];
    [_note becomeFirstResponder];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    self.navigationController.modalInPresentation = NO;
    if (self.isMovingFromParentViewController || self.navigationController.isBeingDismissed) [HTPhoneScan stop];
}

- (BOOL)dirty {
    return ![HTClean(_name.text) isEqualToString:_customer.name] || ![HTClean(_phone.text) isEqualToString:_customer.phone] ||
           ![HTClean(_address.text) isEqualToString:_customer.address] || ![HTClean(_note.text) isEqualToString:_customer.note] ||
           _labelID != [HTStore.shared labelWithID:_customer.labelID].rowID || ![_photos isEqualToArray:_customer.photos] || ![_avatar isEqualToString:_customer.avatar] || _loading > 0 || _unlink;
}

- (void)cancel {
    if (![self dirty]) {
        [self.navigationController popViewControllerAnimated:YES];
        return;
    }
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Bỏ thay đổi chưa lưu?" message:nil
                                                       preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"Sửa tiếp" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:@"Bỏ" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x) {
        [self.navigationController popViewControllerAnimated:YES];
    }]];
    [self presentViewController:a animated:YES completion:nil];
}

- (void)save {
    if ([self commit]) [self.navigationController popViewControllerAnimated:YES];
}

/// Lưu thẻ, báo lỗi nếu không được.
- (BOOL)commit {
    if (_loading > 0) {
        HTShowError(self, @"Đang xử lý ảnh, chờ chút rồi bấm Lưu lại nhé.", nil);
        return NO;
    }
    NSString *name = HTClean(_name.text), *phone = HTClean(_phone.text);
    if (!name.length && !phone.length) {
        HTShowError(self, @"Nhập ít nhất tên hoặc SĐT", nil);
        return NO;
    }
    HTCustomer *c = [HTCustomer new];
    c.rowID = _customer.rowID;
    c.createdAt = _customer.createdAt;
    c.pinned = _customer.pinned;
    c.dueAt = _customer.dueAt;
    c.dueText = _customer.dueText;
    c.name = name;
    c.phone = phone;
    c.address = HTClean(_address.text);
    c.note = HTClean(_note.text);
    c.labelID = _labelID;
    c.photos = _photos;
    c.avatar = _avatar;
    if (!_unlink) {
        c.threadKey = self.thread.key.length ? self.thread.key : _customer.threadKey;
        c.threadLink = self.thread.key.length ? self.thread.link : _customer.threadLink;
        c.threadTitle = self.thread.title.length ? self.thread.title : _customer.threadTitle;
    }
    NSError *error;
    if (![HTStore.shared save:c error:&error]) {
        HTShowError(self, @"Không lưu được", error);
        return NO;
    }
    _customer = c;
    return YES;
}

- (void)openChat {
    [self.view endEditing:YES];
    BOOL unsaved = [self dirty] || (self.thread && ![self.thread.key isEqualToString:_customer.threadKey]);
    if (!unsaved) { HTOpenChat(_customer, self); return; }
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Lưu thẻ trước khi mở chat?" message:nil
                                                       preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"Sửa tiếp" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:@"Lưu và mở" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        if ([self commit]) HTOpenChat(self->_customer, self);
    }]];
    [self presentViewController:a animated:YES completion:nil];
}

- (void)fillName:(NSString *)name { if (!HTClean(_name.text).length) _name.text = name; }

- (void)fillFromMessage:(NSString *)text {
    HTParsed *p = HTParseMessage(text);
    if (!HTClean(_name.text).length && p.name) _name.text = p.name;
    if (!HTClean(_address.text).length && p.address) _address.text = p.address;
    NSMutableArray *extra = [p.phones mutableCopy];
    if (!HTClean(_phone.text).length && extra.count) {
        _phone.text = extra.firstObject;
        [extra removeObjectAtIndex:0];
    }
    [extra removeObject:HTClean(_phone.text)];
    if (extra.count) {
        NSString *line = [@"SĐT khác: " stringByAppendingString:[extra componentsJoinedByString:@", "]];
        NSString *note = HTClean(_note.text);
        if (![note containsString:line]) _note.text = note.length ? [NSString stringWithFormat:@"%@\n%@", note, line] : line;
    }
}

#pragma mark - Bảng

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return _sections.count; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return _sections[section].count; }
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    return _sections[indexPath.section][indexPath.row];
}
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    NSArray *rows = _sections[section];
    if (section == 0) return self.notice;
    return rows == _labelRows ? @"Nhãn" : rows == _infoRows ? @"Số điện thoại" : rows == _photoRows ? @"Ảnh" : rows == _addressRows ? @"Địa chỉ" :
           rows == _noteRows ? @"Ghi chú, nhu cầu khách" : rows.firstObject == _threadCell ? @"Đoạn chat" : rows.firstObject == _dueCell ? @"Nhắc hẹn" : nil;
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section != 0 || !_customer.rowID) return nil;
    NSString *made = [@"Lưu: " stringByAppendingString:HTWhen(_customer.createdAt)];
    BOOL edited = [_customer.updatedAt timeIntervalSinceDate:_customer.createdAt] > 60;
    return edited ? [made stringByAppendingFormat:@"  ·  Sửa: %@", HTWhen(_customer.updatedAt)] : made;
}

- (void)tableView:(UITableView *)tableView willDisplayCell:(UITableViewCell *)cell forRowAtIndexPath:(NSIndexPath *)indexPath {
    cell.backgroundColor = HTCard();
}

- (void)textViewDidChange:(UITextView *)textView {
    // Cho ô giãn theo chữ mà không mất con trỏ.
    [UIView performWithoutAnimation:^{ [self.tableView performBatchUpdates:nil completion:nil]; }];
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    UITableViewCell *cell = _sections[indexPath.section][indexPath.row];
    [self.view endEditing:YES];
    if ([_phoneCells containsObject:cell]) {
        [self useFound:_found[[_phoneCells indexOfObject:cell]]];
    } else if (cell == _scanCell) {
        [self toggleScan];
    } else if (cell == _threadCell) {
        [self openChat];
    } else if (cell == _pasteCell) {
        NSString *text = UIPasteboard.generalPasteboard.string;
        if (text.length) [self fillFromMessage:text];
        else HTShowError(self, @"Chưa có tin nhắn nào được copy, hoặc bạn chưa cho phép dán.", nil);
    } else if (cell == _copyCell) {
        NSMutableArray *lines = [NSMutableArray array];
        for (NSString *s in @[HTClean(_name.text), HTClean(_phone.text), HTClean(_address.text)])
            if (s.length) [lines addObject:s];
        if (!lines.count) return;
        UIPasteboard.generalPasteboard.string = [lines componentsJoinedByString:@"\n"];
        [[UINotificationFeedbackGenerator new] notificationOccurred:UINotificationFeedbackTypeSuccess];
    } else if (cell == _unlinkCell) {
        _unlink = YES;
        [self rebuildSections];
    } else if (cell == _dueCell) {
        __weak typeof(self) weakSelf = self;
        [HTReminderViewController showFor:_customer from:self done:^{ [weakSelf showExtras]; }];
    } else if (cell == _pinCell) {
        _customer.pinned = !_customer.pinned;
        if (![HTStore.shared saveExtras:_customer]) {
            _customer.pinned = !_customer.pinned;
            HTShowError(self, @"Không ghim được", nil);
        }
        [self showExtras];
    } else if (cell == _deleteCell) {
        [self confirmDelete];
    }
}

- (void)call { HTCall(_phone.text); }

- (void)confirmDelete {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Xóa khách này?" message:@"Ảnh của khách cũng bị xóa. Không khôi phục lại được."
                                                       preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"Giữ lại" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:@"Xóa" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x) {
        NSError *error;
        if ([HTStore.shared remove:self->_customer error:&error]) [self.navigationController popViewControllerAnimated:YES];
        else HTShowError(self, @"Không xóa được", error);
    }]];
    [self presentViewController:a animated:YES completion:nil];
}

@end
