import Foundation

// Suite registry — add new suites here.
let tests = TestRunner()
runFileNodeTests(tests)
runFileTreeLoaderTests(tests)
runTreeNavigationTests(tests)
runDocumentLoaderTests(tests)
runBookmarkStoreTests(tests)
runMarkdownRendererTests(tests)
tests.finish()