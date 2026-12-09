extends RefCounted
class_name LoanConfig

## The Loan Officer role's own numbers (ROLE_BOUNDARIES.md: each role's
## numbers live in its own config). Shared slot-system values are in
## DaySchedule.

## Applications one work slot brings to Loan Desk 1 (decisions 2 and 17;
## LoanSlotAdapter).
const APPLICATIONS_PER_SLOT: int = 1

# --- multi-day applications: files waiting for documents (LoanPipeline) ----

## Files that may be open at once (waiting, or returned and not yet decided).
const PIPELINE_MAX: int = 3
## Times one file may ask for more documents.
const MAX_REQUESTS_PER_FILE: int = 2

## Business days from the request to the due day: one item asked for takes
## DUE_DAYS_MIN, each further item one more day, never more than DUE_DAYS_MAX.
const DUE_DAYS_MIN: int = 2
const DUE_DAYS_MAX: int = 5

## When a file's documents come back (against its due day). The three
## shares add up to 1.
const RETURN_ON_TIME: float = 0.70
const RETURN_LATE: float = 0.20
const RETURN_NEVER: float = 0.10
## A late file comes back this many business days after its due day
## (first and last, both possible).
const LATE_DAYS_MIN: int = 1
const LATE_DAYS_MAX: int = 2
## A file that hasn't come back this many business days after its due day
## expires, with no penalty.
const EXPIRES_AFTER_DUE_DAYS: int = 3

## What comes back (the three shares add up to 1): everything asked for,
## everything but one item, or a document that doesn't match what the
## applicant stated.
const QUALITY_COMPLETE: float = 0.75
const QUALITY_INCOMPLETE: float = 0.20
const QUALITY_WRONG: float = 0.05

## The chance that an applicant is truly missing each of the three documents
## that apply only to some applications (the appraisal, the proof of the
## down payment and the letter explaining a late payment or collection). The
## pay stub, the statement and the photo ID are missing when the
## application's own documents say so.
const NEW_ITEM_MISSING_CHANCE: float = 0.08

# --- grading a request for more documents (LoanRequirements.grade_request) ---

## A request whose checklist is exactly right (every truly missing item
## ticked and nothing else): the request's own reward, well under a correct
## final decision (LoanApplication.BEST_DECISION_SCORE, 10), so a request
## followed by that decision (two slots) earns less per slot than deciding a
## good file at once.
const REQUEST_RIGHT_SCORE: int = 3
## Each ticked item that is not missing, and each missing item left unticked.
const REQUEST_WRONG_TICK_SCORE: int = -1
const REQUEST_MISSED_ITEM_SCORE: int = -1
## A request on a file with nothing missing (the whole request, however many
## items were ticked).
const REQUEST_COMPLETE_FILE_SCORE: int = -2
## A request on a file whose problem is a forged or wrong document (the stub
## or statement doesn't show the stated income, the stub is in another
## name, the ID's name or photo doesn't match): more documents can't fix
## that, and Reject naming "could not be verified" is the best answer.
const REQUEST_FORGED_SCORE: int = -3
## Reputation never moves for a request.
const REQUEST_REPUTATION: int = 0

# --- a returned file waiting for a decision (LoanFile, LoanPipeline) -----------

## A returned file not decided within this many business days of the day it
## came back is withdrawn at the start of the next work day.
const DECIDE_WITHIN_DAYS: int = 3
## What a withdrawn file costs (once per file; nothing if it is decided in time).
const WITHDRAWN_SCORE: int = -2
const WITHDRAWN_REPUTATION: int = -1

## A returned file still undecided this many business days after its return
## day is closed quietly at Opening (no penalty, whatever role the player has
## chosen): an applicant doesn't wait for ever. The Loan Officer day rule
## above still comes first.
const ABANDONED_AFTER_DAYS: int = 15

# --- the closing step (LoanClosings, LoanClosing) -----------------------------

## Whether an approval or an accepted counter-offer goes through a closing
## before the loan is booked: on in the game. A static variable, not a
## constant, so tests can turn it off or on (the loan suite starts every test
## with it off, and puts it back to this default afterwards). Read by the
## review screen's decision, nothing else: a closing that exists is always dealt
## with, whatever this says.
const CLOSINGS_ENABLED_DEFAULT: bool = true
static var closings_enabled: bool = CLOSINGS_ENABLED_DEFAULT

## Business days from the approval to the closing, by purpose (the loan's
## bigger the longer the paperwork takes). A purpose not listed uses
## CLOSING_DAYS_DEFAULT.
const CLOSING_DAYS: Dictionary[String, int] = {"Auto": 1, "Personal": 1, "Business": 2, "Home": 3}
const CLOSING_DAYS_DEFAULT: int = 1

## The chance a closing has a problem (the same for every closing), and which
## problem (the four shares add up to 1). The career's first closing is always
## clean.
const CLOSING_PROBLEM_CHANCE: float = 1.0 / 7.0
const CLOSING_MIX_TERMS: float = 0.30
const CLOSING_MIX_EXPIRED_ID: float = 0.25
const CLOSING_MIX_NO_SIGNATURE: float = 0.25
const CLOSING_MIX_NEW_DEBT: float = 0.20

## A terms mismatch changes one figure on the final paperwork. These are how
## far: the amount by this share of it (rounded to $100, at least $100), the
## rate by this many percentage points (in quarter points), the payment by
## this share, the term to this share of the approved term (rounded to whole
## years, at least a year).
const MISMATCH_AMOUNT_SHARE: Array[float] = [0.05, 0.15]
const MISMATCH_RATE_POINTS: Array[float] = [0.5, 2.0]
const MISMATCH_PAYMENT_SHARE: Array[float] = [0.08, 0.20]
const MISMATCH_TERM_SHARES: Array[float] = [0.5, 0.75, 1.25]

## An expired ID on closing day expired this many days before it.
const EXPIRED_ID_DAYS: Array[int] = [1, 400]
## A good ID on closing day expires this many days after it.
const VALID_ID_DAYS: Array[int] = [200, 2000]

## New debt: the total debt-to-income with it lands between these (both over
## LoanApplication.STRETCHED_DTI, 43%), but the new payment is never less than
## NEW_DEBT_MIN_SHARE of monthly income (a debt that was already over 43% still
## gets visibly worse). Whole $10 payments, at least NEW_DEBT_MIN_PAYMENT.
const NEW_DEBT_DTI_RANGE: Array[float] = [0.44, 0.50]
const NEW_DEBT_MIN_SHARE: float = 0.03
const NEW_DEBT_MIN_PAYMENT: float = 50.0

## A closing not handled within this many Loan Officer days after its due day
## lapses at the start of the next work day (only days whose recorded role was
## Loan Officer count). It costs what a withdrawn file does
## (WITHDRAWN_SCORE and WITHDRAWN_REPUTATION, never so much Reputation that it
## reaches 0).
const CLOSING_LAPSE_DAYS: int = 3
## Whether a closing that lapses for a good applicant (low risk, documents
## fine) counts as a good applicant turned away (the loan book applies it).
const LAPSED_GOOD_APPLICANT_TURNED_AWAY: bool = true

# --- what a closing is worth (LoanBookManager.fund() and stop()) -------------------

## Funding a closing with nothing wrong with it: the work done, well under a
## correct decision (LoanApplication.BEST_DECISION_SCORE, 10).
const CLOSING_FUND_CLEAN_SCORE: int = 5
## Stopping a closing with a real problem: a good catch.
const CLOSING_STOP_PROBLEM_SCORE: int = 8
const CLOSING_STOP_PROBLEM_REPUTATION: int = 1
## Stopping a closing with nothing wrong with it (a good applicant lost is also
## counted as turned away).
const CLOSING_STOP_CLEAN_SCORE: int = -3
## Funding a closing with a problem: a serious mistake (the loan is booked on
## the unverified odds).
const CLOSING_FUND_PROBLEM_SCORE: int = -10
const CLOSING_FUND_PROBLEM_REPUTATION: int = -2
# --- loan servicing (LoanServicing): late and defaulting loans the player can act on --------
## Whether servicing is on in the game: on. A static variable, not a constant, so
## tests can turn it off or on (the loan suite starts every test with it off, and
## puts it back to this default afterwards), like closings_enabled. Read by the
## loan book's End of Day (applying the day's actions) and the Loan Officer screen
## (the button); with it off the game is exactly as it was before servicing.
const SERVICING_ENABLED_DEFAULT: bool = true
static var servicing_enabled: bool = SERVICING_ENABLED_DEFAULT
## Of the loans that would default, the share that is a temporary hardship (a
## payment plan can save it) rather than a borrower who cannot pay, by the loan's
## risk tier, and for any loan made on documents that didn't check out.
const HARDSHIP_SHARE: Dictionary = {
	LoanApplication.RiskTier.LOW: 0.50,
	LoanApplication.RiskTier.MEDIUM: 0.40,
	LoanApplication.RiskTier.HIGH: 0.30,
}
const HARDSHIP_SHARE_UNVERIFIED: float = 0.10
## How often what contacting the borrower turns up points at the real cause;
## otherwise it reads like one of the other two.
const CONTACT_ACCURACY: float = 0.85
## The actions the player may take across all cases in one business day.
const SERVICING_DAILY_CAP: int = 2
## The first day a case can be acted on is this many business days after the
## late notice, the last this many before the day its outcome is settled.
const SERVICING_FIRST_DAY_AFTER_NOTICE: int = 1
const SERVICING_LAST_DAYS_BEFORE_SETTLED: int = 1
## A payment plan gives up this share of the loan (as written-off loss).
const PLAN_CONCESSION_SHARE: float = 0.04
## Referring to the bank's recovery team recovers this share of the loss.
const COLLECTIONS_RECOVERY_SHARE: float = 0.25
## Score for each action by what the cause turned out to be (0 when not listed).
## A reminder helps a borrower who forgot and bothers one who didn't; a plan on a
## hardship rescues the loan and on any other case gives money away for nothing;
## collections pays on a borrower who cannot pay and loses a recoverable loan or
## a forgetful borrower otherwise.
const REMINDER_FORGOT_SCORE: int = 2
const REMINDER_WASTED_SCORE: int = -1
const PLAN_RESCUE_SCORE: int = 8
const PLAN_WASTED_SCORE: int = -2
const COLLECTIONS_RIGHT_SCORE: int = 8
const COLLECTIONS_WRONG_SCORE: int = -4
## The End of Day shows at most this many servicing result lines (rescued,
## recovered, and so on) after the line that counts the day's actions, then
## "… and N more".
const SERVICING_MAX_RESULT_LINES: int = 3

# --- the lending quality rating (LoanBookManager.rate()) ----------------------------
## Each part scores 100 at or better than its GOOD figure and 0 at or worse than
## its BAD one, linearly in between; the rating is the average of the rated
## parts, never more than WEAKEST_PART_MARGIN above the weakest.
## Defaults per loan settled.
const DEFAULT_RATE_GOOD: float = 0.07
const DEFAULT_RATE_BAD: float = 0.15
## Losses per dollar settled.
const LOSS_RATE_GOOD: float = 0.04
const LOSS_RATE_BAD: float = 0.08
## Good applicants turned away per good applicant seen (full marks at none).
const TURNED_AWAY_BAD: float = 0.35
## Defaults and losses are not rated at all until this many loans have settled in
## the period: early in a career almost nothing has settled, and a handful of
## loans says nothing about how the lender does. Until then the rating leans on
## the turned-away and exposure parts.
const MIN_SETTLED_TO_RATE: int = 10
## Once they are rated, defaults and losses are measured against at least
## MIN_SETTLED loans (and turned-away against MIN_GOOD_SEEN good applicants), so
## a few settled loans can't swing the rating: 10 settled with one default
## reads as 1 in 40, not 1 in 10. MIN_SETTLED_TO_RATE says when to start
## looking; MIN_SETTLED is the size of the sample the figures are read against.
const MIN_SETTLED: int = 40
const MIN_GOOD_SEEN: int = 10
## Exposure: the share of the dollars lent that went to loans booked as HIGH
## risk or on documents that did not check out. Known when the loan is booked,
## so it carries no luck of the draw. Rated only once EXPOSURE_MIN_LOANS loans
## were made in the period.
const EXPOSURE_GOOD: float = 0.05
const EXPOSURE_BAD: float = 0.22
const EXPOSURE_MIN_LOANS: int = 10
## A report rated Sound or Strong on a book with at least this share of risky
## dollars gets a caution line: good results on a risky book can be luck. (Exposure
## caps a Sound report at about 12.6% risky, so a higher figure could never fire.)
const CAUTION_RISKY_SHARE: float = 0.08
## The score is never more than this above its weakest part: too lenient and too
## strict are both costly, and neither is offset by doing the other well.
const WEAKEST_PART_MARGIN: float = 10.0
## The bands: the lowest score of each.
const BAND_STRONG_MIN: float = 85.0
const BAND_SOUND_MIN: float = 65.0
const BAND_WEAK_MIN: float = 40.0
