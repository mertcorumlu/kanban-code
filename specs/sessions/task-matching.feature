Feature: Matching open sessions to tasks
  As a developer who starts Claude Code in my own terminals
  I want each open session attached to the task it works on
  So that the board follows the work without linking by hand

  Scenario: An open session is attached to its task
    Given a task without a session, and an open Claude session in the same project
    When a small model judges from the prompts that the session works on the task
    Then the session is attached and the task moves to "In Progress"

  Scenario: A background session or a fork is an open session too
    Given a Claude session that was forked or sent to the background, and got a prompt
    Then it is matched and listed like any other open session
    And a spare session Claude Code keeps ready, without a prompt, is not

  Scenario: The session's name decides when the prompts do not
    Given two tasks that look alike, and a session whose newest prompts are vague
    Then the session's name is what the model judges by

  Scenario: A session in another project is never attached
    Given the only open task belongs to another project
    Then the session is not attached to it, whatever the model answers

  Scenario: A session without a task becomes a suggestion
    Given no task fits an open session
    Then Backlog shows a suggested task for it
    And adding it creates a task attached to the session
    And dismissing it keeps it away

  Scenario: A card unlinks its session
    Given a task is attached to a session open outside Kanban
    When I right-click the card and choose "Unlink Claude Session"
    Then the session has no task

  Scenario: A card is linked to a session by hand
    Given a task with no terminal of its own
    When I choose "Add Link", then "Session", and pick an open or closed Claude session
    Then the task has that session
    And the task that had the session before has none

  Scenario: A detached session stays detached
    Given I detach a session from its task
    Then it is not matched to that task again unless I attach it by hand

  Scenario: A card says what Claude is doing
    Given a task whose Claude session is open
    Then its tag reads "Coding" with a hopping icon while Claude works
    And "Waiting for you" with a hopping icon while a question or permission prompt is on screen
    And "Idle" with a still icon otherwise
    And the icon stays still when the system asks for reduced motion

  Scenario: The model is asked only when something changed
    Given nothing changed in the tasks or the prompts of unattached sessions
    Then no model call is made
    And calls are at least one minute apart

  Scenario: A session open in a terminal of mine is not resumed twice
    Given a task whose session is open outside Kanban
    Then its terminal tab says the session is open in another terminal
    And it offers no resume until the session is closed there

  Scenario: Sessions of the Claude app count too
    Given a Claude Code session in the Claude app on this Mac
    When it is not archived and was active in the last 7 days
    Then it is listed and matched like a session in a terminal
