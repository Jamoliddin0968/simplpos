# Product

<!-- impeccable:product-schema 1 -->

> Written from repository evidence on 2026-12-05. The init interview was interrupted, so every fact below is
> inferred from the code and docs and has not yet been confirmed by the owner. Items marked **(unconfirmed)**
> need a yes/no before they steer a decision.

## Platform

web

The marketing site (`website/`) and the owner/admin panel (`admin/`) are web. The cashier also ships as a
Flutter desktop app for Windows and macOS (`desktop_pos/`); it is desktop, not iOS/Android.

## Users

- **Shop owner** in Uzbekistan running one grocery shop / market with one or more registers. Buys the
  subscription, watches sales, stock and debts from the web cabinet. **(unconfirmed: size of shop)**
- **Cashier** at the register: scans barcodes, takes mixed payment, handles returns and closes the shift.
  Works fast, keyboard and scanner driven (F2/F4/F8/F9).
- **Manager / admin** inside the shop: catalog, supply, inventory, roles, approves discounts over limit by PIN.

## Product Purpose

SimplPOS is a POS and stock-keeping system for retail shops in Uzbekistan: register, stock by batch, shifts,
customer debt (nasiya), suppliers and reports, all on one set of data. Success: a shop goes from a catalog file
to its first closed shift with a trained cashier, and the owner can see what happened during the shift.

## Positioning

**(unconfirmed)** What the code supports that a generic POS often does not, for this market:

- nasiya built into the register: debt limit, due dates, FIFO repayment, reminders, reconciliation act;
- batch stock with expiry dates and FEFO, multiple packages per product, scale barcodes, DataMatrix marking;
- a Windows local install where server, database and cashier run on one PC with no internet needed for sales;
- one flat subscription per shop.

## Operating Context

- Mixed payment: cash + card + Click/Payme; unpaid part goes to nasiya.
- Barcode scanner acts as a keyboard (code + Enter); 80 mm receipt printing via the OS printer.
- Two deployment modes: multi-shop cloud (one server, a PostgreSQL schema per shop, login decides the shop)
  and a single-shop Windows local install (`deploy/windows/`).
- Fiscal integration (MXIK, VAT, marking, fiscal sign) is modelled but not connected yet: no tax key.

## Capabilities and Constraints

- Currency: so'm only. Money `decimal(14,2)`; no floats.
- Returns only by receipt. Documents are never deleted, only cancelled.
- Site pricing (from `website/src/main.jsx`): 249 000 so'm/month or 2 739 000 so'm/year per shop with one
  register; remote onboarding 490 000 so'm; extra register 79 000 so'm/month.
- Demo requests post to `POST /api/v1/demo-requests/` and are stored in Django.

## Brand Commitments

- Name: **SimplPOS** (written as one word, "POS" part highlighted in the current logo).
- Languages: app UI in Uzbek (Latin); website in Russian (`/`) and Uzbek (`/uz/`).
- Uzbek terms used as-is in Russian copy where the market uses them: **nasiya**.

## Evidence on Hand

- `website/public/social.jpg` — photo of a cashier scanning products (used on the site).
- `website/public/icon.png` — app icon.
- No customer logos, testimonials, case studies, shop counts or press exist. Do not invent them.
- No public contact details (phone, Telegram, address, legal entity) exist in the repo. Do not invent them.

## Product Principles

1. The register never slows the cashier down: keyboard and scanner first.
2. One set of data: what the cashier rings up is what the owner sees.
3. Money and stock are exact and auditable; nothing is silently edited or deleted.
4. Say only what the product actually does today; fiscal integration is not live yet.
