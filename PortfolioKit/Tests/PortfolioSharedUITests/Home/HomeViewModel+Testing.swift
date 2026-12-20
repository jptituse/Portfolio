@testable import PortfolioSharedUI

extension HomeViewModel {
    /// Focus goes down Home's rows one by one to the last, each placed by the time it gets there: Home
    /// shows only a few rows past focus, so a test that looks at every row goes down to it first.
    func goDownToTheLastRow() async {
        var row = 0
        while row < groups.count {
            await focusEntered(row: groups[row].id)
            row += 1
        }
    }
}
