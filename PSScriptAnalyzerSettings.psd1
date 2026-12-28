@{
    # Scripts run unattended under an RMM agent, so interactive-only rules don't apply.
    Severity     = @('Error', 'Warning')
    ExcludeRules = @(
        'PSUseShouldProcessForStateChangingFunctions',
        'PSUseSingularNouns',
        'PSAvoidUsingPlainTextForPassword'
    )
}
