# E27 — Bank and bags side by side

## Summary

At any bank (own bank, warband bank, guild bank) the bags and the bank show in two windows next to each other, so both are visible at once and items move between them.

## Context

- E12 put the bank inside the bag window (Bags | Bank | Both, the game's `BankFrame` kept open but invisible) and left two windows side by side out of scope.
- Own bank and warband bank are ordinary bag IDs, so a second Tradewright window can reuse the bag window's frame, categories, live slots and move logic.
- The guild bank is not made of bag IDs (`GetGuildBankItemInfo`, `PickupGuildBankItem`) and has tab rights, withdrawal limits and a log. The game's `GuildBankFrame` stays; the bag window docks beside it.
- Forever has no warband bank; the guild bank only where the client ships it. Both are capability checks.
- Mockups: "Tradewright Screens" canvas, section "Proposed, not built yet: bank and bags side by side" (artboards BankSideRegular, BankSideGuild, BankSideWarband).

## Scope

- F184: Bank window beside the bag window (own bank, warband bank)
- F185: Bags beside the guild bank

## Acceptance criteria

- [ ] F184 and F185 done
- [ ] At each kind of bank, bags and bank are visible at once without overlap, on screen at UI scale 1.0 and 0.64
- [ ] With the setting off, behaviour is as in E12, without `/reload`
- [ ] Retail and Forever both load the module; `npm test` passes, new code within lint limits

## Verification

```bash
npm test
```

In-game (full restart if files are added): open the bank, the warband bank (retail) and the guild bank; move items both ways; toggle the setting while the bank is open.

## Dependencies

- E12

## Out of scope

- Rebuilding the guild bank in Tradewright (its tabs, log, gold, withdrawal limits)
- Deposit buttons from the mockups ("Deposit all reagents", warband gold deposit/withdraw), buying bank tabs
