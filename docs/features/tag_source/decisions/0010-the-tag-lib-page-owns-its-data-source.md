# 0010 - The tag lib page owns its data source

- Status: accepted
- Date: 2026-12-19

## Context

`TagLibPage` created its `TagLibDataSource` with `useMemoized` and never
disposed it. The generic paginated browser does not dispose the data source it
is given (the caller owns it), so every visit left a listener on the tag store
for the rest of the process.

## Decision

The page disposes the data source it created, through an effect whose cleanup
runs when the instance changes or the page unmounts. A live-instance counter is
exposed for the regression test.

## Consequences

- Leaving the tag lib drops its subscription.
- A locale change (which recreates the source) disposes the previous one.
