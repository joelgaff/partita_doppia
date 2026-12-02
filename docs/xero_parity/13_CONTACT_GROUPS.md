# 13 — Contact groups

Xero's contact groups. This organisation uses three: a customers group, a suppliers group, and a
contract-labour group (which feeds the 1099 work in plan 12). Small, with no dependencies.

## What Xero has

- Contacts → Groups: named groups listed in the Contacts menu, each a filtered contact list.
- A contact can be in several groups. Add or remove from the contact page, or tick contacts on
  the list and "Add to group".
- Groups filter some reports (aging, contact transactions) and pick payees for 1099 rules.
- Xero's contact export has no group column, so groups have to be recorded by hand
  (README checklist step 4).

## What we have

`Contact` with `kind` (customer / supplier / both), the contacts index with the `search` Stimulus
controller and a Turbo frame, and `Searchable`.

## Design

- `ContactGroup` (organisation, `name` unique per organisation) and `ContactGroupMembership`
  (group, contact, unique pair). Name entities, not values.
- Contacts index: a group filter (tabs or a select in the search frame). On the list, ticks plus
  "Add to group" and "Remove from group" (reuse the `checklist` Stimulus controller from
  recoding). Contact page: the group chips, add and remove.
- `ContactGroupsController` (index, create, update, destroy) under Contacts. The sidebar lists
  groups under Contacts, as Xero's menu does.
- Report filter: plan 01's options gain `contact_group_id`. `Reports::LineSource` and the aging
  and register reports honour it.
- Import: a small CSV import (`group, contact name`) for recreating the Xero groups. Match
  contacts by name, and report the ones not found.

## Tests first

1. Membership uniqueness. Deleting a group leaves its contacts.
2. Bulk add and remove from the index. The filter shows only members.
3. AR aging filtered by group.
4. The group CSV import: matches, misses reported.

## Prompt

> Build plan 13 in `docs/xero_parity/13_CONTACT_GROUPS.md`: `ContactGroup` with memberships,
> a group filter and bulk add/remove on the contacts index, group chips on the contact page, a
> `contact_group_id` report filter, and a small CSV import to recreate Xero's groups. Tests first.
