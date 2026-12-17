# Battle question timer

The routed battle scenes use a shared 120-second (02:00) countdown for each valid question. The countdown begins only after the question and answer choices have loaded, and a fresh 02:00 is shown for the next question.

## Timeout behavior

The requested timeout behavior is implemented as a default game rule: an unanswered question records one incorrect attempt, removes one player heart through the existing `PlayerHealth` system, leaves enemy health unchanged, and advances after a brief visible `TIME'S UP!` result. If health reaches zero, the existing defeat sequence runs. A generation token and immediate answer deactivation ensure the answer and timeout paths cannot both resolve one question. The timer is a pausable scene node, so it follows the existing SceneTree pause behavior and is destroyed with its battle scene.

This rule does not replace GameState's playtime allowance or quest/session clocks. The inspected routed battle scenes had no separate per-question timer rule that conflicts with this default.

## Shared coverage

`QuizManager.gd` provides the timer and places each existing HP frame and heart row over the corresponding character using the live sprite bounds. The active routes covered are the male/female Bandit, Boss Bandit, Wizard, and Teacher scenes. The separate legacy `male_vs_boss_bandit.tscn` is not referenced by the encounter router and has no `QuizManager`; the routed male Boss Bandit scene is `male_vs_boss.tscn`.

`tools/battle_timer_ui_test.gd` covers all eight routed scenes and uses a local synthetic question provider. It does not make HTTP calls or write production/save data.
