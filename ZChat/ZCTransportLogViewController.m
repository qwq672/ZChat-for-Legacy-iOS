#import "ZCTransportLogViewController.h"
#import "ZCTransportLog.h"
#import "ZCUI.h"
#import "ZCUtil.h"

@interface ZCTransportLogViewController ()
@property (nonatomic, strong) UITextView *textView;
@end

@implementation ZCTransportLogViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"网络诊断";
    self.view.backgroundColor = ZCLightBackgroundColor();

    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"清空"
                                                                              style:UIBarButtonItemStylePlain
                                                                             target:self
                                                                             action:@selector(clearTapped)];

    self.textView = [[UITextView alloc] initWithFrame:self.view.bounds];
    self.textView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.textView.editable = NO;
    self.textView.font = [UIFont systemFontOfSize:12.0];
    self.textView.backgroundColor = [UIColor clearColor];
    if (!ZCIsFlatStyle()) {
        self.textView.backgroundColor = [UIColor colorWithWhite:0.95 alpha:1.0];
    }
    [self.view addSubview:self.textView];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self reloadContent];
}

- (void)reloadContent {
    NSString *content = [ZCTransportLog content];
    if (content.length == 0) {
        content = @"（暂无日志）\n\n日志记录每个 mbedTLS 请求的结果：状态码、字节数或错误详情。";
    }
    self.textView.text = content;
    self.textView.contentOffset = CGPointZero;
}

- (void)clearTapped {
    [ZCTransportLog clear];
    [self reloadContent];
}

@end
