import Foundation

// Suite registry — add new suites here.
let tests = TestRunner()
runFileNodeTests(tests)
runFileTreeLoaderTests(tests)
runTreeNavigationTests(tests)
runAppStoresTests(tests)
runIteration2Tests(tests)
runDocumentLoaderTests(tests)
runBookmarkStoreTests(tests)
runMarkdownRendererTests(tests)
runWikilinkTests(tests)
tests.finish()