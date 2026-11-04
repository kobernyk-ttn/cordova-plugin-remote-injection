#import "CDVRemoteInjectionWKWebViewDelegate.h"
#import "CDVRemoteInjectionWebViewBaseDelegate.h"

#import <Foundation/Foundation.h>

#define kDidFinishLoad @"DidFinishLoad"
#define kDidStartProvisionNavigation @"DidStartProvisionNavigation"
#define kDidCommitNavigation @"DidCommitNavigation"
#define KDidFailNavigation @"DidFailNavigation"
#define KDidFailProvisionalNavigation @"DidFailProvisionalNavigation"

@implementation CDVRemoteInjectionWKWebViewNavigationDelegate
@dynamic wrappedDelegate;

- (void)webView:(WKWebView *)webView didFinishNavigation:(WKNavigation *)navigation
{
    [self.webViewDelegate onWebViewDidFinishLoad:webView];
    
    if ([self.wrappedDelegate respondsToSelector:@selector(webView:didFinishNavigation:)]) {
        [self.wrappedDelegate webView:webView didFinishNavigation:navigation];
    }
}

- (void)webView:(WKWebView *)webView didStartProvisionalNavigation:(WKNavigation *)navigation
{
    [self.webViewDelegate onWebViewDidStartProvisionalNavigation];
    
    if ([self.wrappedDelegate respondsToSelector:@selector(webView:didStartProvisionalNavigation:)]) {
        [self.wrappedDelegate webView:webView didStartProvisionalNavigation:navigation];
    }
}

- (void)webView:(WKWebView *)webView didCommitNavigation:(WKNavigation *)navigation
{
    [self.webViewDelegate onWebViewDidCommitNavigation:webView];

    if ([self.wrappedDelegate respondsToSelector:@selector(webView:didCommitNavigation:)]) {
        [self.wrappedDelegate webView:webView didCommitNavigation:navigation];
    }
}

- (void)webView:(WKWebView *)webView didFailProvisionalNavigation:(WKNavigation *)navigation withError:(NSError *)error;
{
    [self.webViewDelegate onWebViewDidFailNavigation:error];
    
    if ([self.wrappedDelegate respondsToSelector:@selector(webView:didFailProvisionalNavigation:withError:)]) {
        [self.wrappedDelegate webView:webView didFailProvisionalNavigation:navigation withError:error];
    }
}

- (void)webView:(WKWebView *)webView didFailNavigation:(WKNavigation *)navigation withError:(NSError *)error;
{
    [self.webViewDelegate onWebViewDidFailNavigation:error];
    
    if ([self.wrappedDelegate respondsToSelector:@selector(webView:didFailNavigation:withError:)]) {
        [self.wrappedDelegate webView:webView didFailNavigation:navigation withError:error];
    }
}

@end

@implementation CDVRemoteInjectionWKWebViewDelegate
{
    CDVRemoteInjectionWKWebViewNavigationDelegate *ourDelegate;

    BOOL cordovaInjected;
    NSUInteger navigationGeneration;
}

- (void)initializeDelegate:(CDVRemoteInjectionPlugin *)plugin
{
    self.plugin = plugin;
    
    //Wrap the current delegate with our own so we can hook into web view events.
    WKWebView *webView = [plugin findWebView];
    ourDelegate = [[CDVRemoteInjectionWKWebViewNavigationDelegate alloc] init];
    ourDelegate.wrappedDelegate = [webView navigationDelegate];
    ourDelegate.webViewDelegate = self;
    
    [webView setNavigationDelegate:ourDelegate];
}

/*
 After page load inject cordova and its plugins.
 */
- (void) onWebViewDidFinishLoad:(WKWebView *)webView;
{
    [self cancelRequestTimer];
    
    [self injectIfReady:webView];
}

- (BOOL) isAllowedInjectionURL:(NSURL *)url
{
    if (![url.scheme.lowercaseString isEqualToString:@"https"]) {
        return NO;
    }

    NSString *host = url.host.lowercaseString;
    if (host.length == 0) {
        return NO;
    }

    for (NSString *allowed in self.plugin.allowedHosts) {
        if ([host isEqualToString:allowed] || [host hasSuffix:[@"." stringByAppendingString:allowed]]) {
            return YES;
        }
    }

    return NO;
}

- (void) onWebViewDidStartProvisionalNavigation
{
    navigationGeneration++;
    [self webViewRequestStart];
}

- (void) onWebViewDidCommitNavigation:(WKWebView *)webView
{
    navigationGeneration++;
    cordovaInjected = NO;
    [self scheduleEarlyInjection:webView generation:navigationGeneration attempt:0];
}

- (void) scheduleEarlyInjection:(WKWebView *)webView generation:(NSUInteger)generation attempt:(NSInteger)attempt
{
    if (webView == nil || cordovaInjected || generation != navigationGeneration || attempt > 150) {
        return;
    }
    if (![self isAllowedInjectionURL:webView.URL]) {
        return;
    }

    [self injectIfReady:webView];

    __weak CDVRemoteInjectionWKWebViewDelegate *weakSelf = self;
    __weak WKWebView *weakWebView = webView;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [weakSelf scheduleEarlyInjection:weakWebView generation:generation attempt:attempt + 1];
    });
}

- (void) injectIfReady:(WKWebView *)webView
{
    if (cordovaInjected || ![self isAllowedInjectionURL:webView.URL]) {
        return;
    }

    NSUInteger generation = navigationGeneration;
    __weak CDVRemoteInjectionWKWebViewDelegate *weakSelf = self;
    __weak WKWebView *weakWebView = webView;

    [webView evaluateJavaScript:@"(!!document.head && !window.cordova)" completionHandler:^(id ready, NSError *probeError) {
        CDVRemoteInjectionWKWebViewDelegate *strongSelf = weakSelf;
        WKWebView *strongWebView = weakWebView;
        if (strongSelf == nil || strongWebView == nil || probeError != nil || ![ready boolValue]) {
            return;
        }
        if (strongSelf->cordovaInjected || generation != strongSelf->navigationGeneration
                || ![strongSelf isAllowedInjectionURL:strongWebView.URL]) {
            return;
        }

        strongSelf->cordovaInjected = YES;
        [strongWebView evaluateJavaScript:[strongSelf buildInjectionJS] completionHandler:nil];
    }];
}

- (void) onWebViewDidFailNavigation:(NSError *)error
{
    [self loadPageFailure:error];
}

/*
 * Returns true if the webView is loading a request.
 */
-(BOOL) isLoading
{
    WKWebView *webView = [self.plugin findWebView];
    return webView.loading;
}

/*
 * Inovked when the user wants to retry the current request.
 */
-(void) retryCurrentRequest
{
    WKWebView *webView = [self.plugin findWebView];
    
    [webView stopLoading];
    [webView reload];
}

@end
