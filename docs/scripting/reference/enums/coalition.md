# Coalition Enums

The `coalition.side` enum contains the numeric IDs of the three coalitions. Functions such as [`coalition.getGroups`](../singletons/coalition.md#coalitiongetgroups) accept one of these IDs as their `coalitionID` argument.

## coalition.side

Countries are identified by numeric IDs from the `country.id` enum. A unit's country determines its coalition. The `coalition.side` enum lists the three coalitions:

```lua
coalition.side = {
    NEUTRAL = 0,
    RED = 1,
    BLUE = 2
}
```

Some functions such as `markupToAll` accept a coalition value of -1, which means "all coalitions."

## See Also

- [coalition](../singletons/coalition.md) - Coalition management functions
