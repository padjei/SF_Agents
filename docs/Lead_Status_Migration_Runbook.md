# Lead Status Migration — Operator Runbook

**Ticket:** SF Unification — Migrate Existing Lead Statuses and Initialize New Lead Fields
**Target org:** Production
**Runner:** must be a **System Administrator** (Modify All Data — required to re-label converted Leads)

> This migration is a **manual, gated, one-time** operation. Nothing runs on a schedule.
> The status phase is **reversible**; the conversion phase is **irreversible**.

---

## 1. What the migration does

| Legacy status | Count* | Result |
|---|---:|---|
| New | 174,179 | **Untouched** (stays New) |
| In Progress | 56,791 | → Contact Attempted |
| Disqualified | 13,208 | → Closed · Closed Reason "Disqualified" |
| Disengaged | 3,263 | → Exhausted |
| Follow Up | 232 | → Contact Attempted |
| Closed | 301 | → Closed |
| Item Created / No documents | 7 | → Closed · Closed Reason "To be reviewed" |
| Converted *(IsConverted=true)* | 9,946 | Stays Converted |
| **Qualified *(IsConverted=true)*** | 5,748 | **Re-labeled to Converted** |
| **Qualified *(IsConverted=false)*** | 1,901 | **Converted** (Account/Contact/Opportunity created) |
| Prospect / Doesn't answer the calls / Already has health plan… | ~5 | → **Exception** (Ops review) |
| Converted *(IsConverted=false)* anomaly | 15 | → **Exception** (Ops review) |

\* Approximate, as of last check — figures drift with live traffic.

**End state:** all converted Leads on `Status = Converted`; New untouched; everything else on the future-state lifecycle or documented as an exception.

---

## 2. Prerequisites (before the run)

### 2a. Metadata to deploy to Production
- **Lead fields:** `Legacy_Lead_Status__c`, `Original_Closure_Value__c`, `Migration_Batch_Id__c`, `Migration_Date_Time__c`, `Transformation_Result__c`, `Exception_Reason__c`, `Reconciliation_Status__c`
- **`Closed_Reason__c`** new dependent values: **Disqualified**, **To be reviewed** (mapped to controlling value `Status = Closed`)
- **LeadStatus** future-state values active: **Contact Attempted**, **Exhausted**, **Closed** *(New, Converted already exist)*
- **Custom permission** `Bypass_Lead_Automation`
- **Permission set** `Lead_Migration_Runner`
- **CMDT** `Lead_Status_Mapping__mdt` (type + fields + 15 mapping records)
- **Apex:** `LeadStatusMigrationBatch`, `QualifiedConversionBatch`, `LeadMigrationRollbackBatch`, `LeadMigrationReconciliation` + test classes
- **Flow guards** (bypass-check decision): `Lead_After_Save`, `Lead_Before_Save`, `F9_LSP_Add_or_Update`, `Lead_Assign_Latest_Opportunity`
- **Trigger guard:** `LeadConversionOwnerTrigger`

### 2b. Data / config that must exist in Production
- [ ] **Carrier record named exactly `Other`** (required for the Opportunity `Carrier_Lookup__c`; the batch matches `WHERE Name = 'Other'`)
- [ ] Opportunity `Opportunity_Sub_Type__c` value **Other** exists *(confirmed — 276 in use)*
- [ ] Opportunity StageName **Qualification** and Type **Other** exist *(confirmed)*

### 2c. Access
- [ ] Migration runner is a **System Administrator** (Modify All Data)
- [ ] `Lead_Migration_Runner` permission set **assigned** to the runner (`sf org assign permset -n Lead_Migration_Runner`)

### 2d. Sign-offs (Definition of Done)
- [ ] Product, Operations, Data, and Salesforce owners approve the mapping + run
- [ ] Ops approves: `Opportunity_Sub_Type__c = Other` default; disposition of the 3 ambiguous statuses + 15 Converted-not-converted anomalies

---

## 3. Suppress managed automation (config — cannot be done in code)

The status batch bypasses **custom** Lead flows/triggers automatically (via `Bypass_Lead_Automation` on the runner). The **managed** packages must be suppressed manually so the bulk update doesn't sync to dialer/marketing or fail on callouts:

- [ ] **Five9 List Sync (five9_lsp2)** — disable Lead list sync / triggers via Five9 configuration for the run window
- [ ] **Five9 CTI Adapter (Five9 `updateLeadTrigger`)** — disable per Five9 admin config
- [ ] **Mailchimp (mone `McLeadTrigger`)** — pause the Mailchimp connector / Lead sync
- [ ] **Leave DLRS running** (`dlrs_LeadTrigger`) — rollups should stay accurate

> Record the exact toggles you flip here so they can be reversed in Step 6.

---

## 4. Execution (low-traffic window)

Run each block as anonymous Apex, as the migration runner. Use small batch sizes to avoid `UNABLE_TO_LOCK_ROW` contention with any live traffic.

**Step 1 — Pre-migration snapshot**
```apex
LeadMigrationReconciliation.logSnapshot('PRE-MIG');
```

**Step 2 — Status migration** (remap + New-skip + exceptions + converted re-label)
```apex
Database.executeBatch(new LeadStatusMigrationBatch('MIG-2026MMDD-STATUS'), 200);
```
Wait for completion (monitor Setup → Apex Jobs).

**Step 3 — Post-migration snapshot + reconcile**
```apex
LeadMigrationReconciliation.logSnapshot('POST-MIG');
System.debug(LeadMigrationReconciliation.resultCounts('MIG-2026MMDD-STATUS'));
System.debug('processed=' + LeadMigrationReconciliation.processedCount('MIG-2026MMDD-STATUS'));
```
- [ ] PRE vs POST **total Lead count is identical** (migration never creates/deletes Leads)
- [ ] `processedCount` == sum of `resultCounts`
- [ ] Result counts look sane vs Section 1

**Step 4 — Review exceptions**
```apex
System.debug(LeadMigrationReconciliation.exceptions('MIG-2026MMDD-STATUS'));
```
Export and hand to Operations for remediation.

**Step 5 — Qualified conversion** (irreversible — use a **distinct** batch id)
```apex
Database.executeBatch(new QualifiedConversionBatch('MIG-2026MMDD-CONV'), 100);
```
Verify: `resultCounts('MIG-2026MMDD-CONV')` and spot-check created Opportunities (Stage Qualification / Type Other / Sub Type Other / Carrier Other / CloseDate = run+7).

---

## 5. Reconciliation (Definition of Done)
- [ ] Pre/post totals reconcile
- [ ] No **active** Lead classified as Converted (anomalies are Exceptions, not Converted)
- [ ] Closed Leads have valid Closed Reasons where derivable
- [ ] Legacy status preserved in `Legacy_Lead_Status__c` for every processed record
- [ ] Exception feed delivered to Operations
- [ ] Intake & communication summaries reconcile (DLRS rollups — separate from this migration)

---

## 6. Re-enable managed automation
- [ ] Re-enable Five9 List Sync / triggers
- [ ] Re-enable Five9 CTI Adapter Lead trigger
- [ ] Resume Mailchimp connector
- [ ] Confirm the live inbound path (Manual Intake Form → Intake After Save) works normally

---

## 7. Rollback (status phase only)

If the **status** migration must be reversed:
```apex
Database.executeBatch(new LeadMigrationRollbackBatch('MIG-2026MMDD-STATUS'), 200);
```
Restores `Status` + `Closed_Reason` from the preserved legacy values and clears control fields.

> **Cannot** be rolled back: the **conversion** phase (`MIG-2026MMDD-CONV`). Lead conversion is irreversible — the created Account/Contact/Opportunity remain. This is why the two phases use **distinct batch ids** — rolling back the status id never touches conversions.

---

## 8. Post-migration cleanup (later, optional)
- Retire the legacy LeadStatus values (In Progress, Disqualified, Qualified, Disengaged, Follow Up, Item Created, No documents, Doesn't answer the calls, Prospect, Already has health plan…) from the picklist once records are migrated. Converted Leads frozen on a legacy value keep it as an orphaned value (harmless).
- Un-assign `Lead_Migration_Runner` from the runner if the elevated access is no longer needed.

---

## Reference — key facts learned during build/validation
- **Re-labeling converted Leads requires Modify All Data** (object-level "Modify All Lead" is not enough → `CANNOT_UPDATE_CONVERTED_LEAD`). MAD cannot be granted via permission set (≈40 dependencies) → runner must be a System Administrator.
- **Bulk Lead updates fail if managed automation runs** (`inaccessible field: IsConverted` in batch context) — the engine mitigates by writing **minimal update objects**, but managed suppression (Step 3) is still required to avoid dialer/marketing side-effects.
- **All 7 active Opportunity validation rules verified** to not fire for the migration Opp (Type=Other, Stage=Qualification, not Won, CloseDate set).
- Batches are **idempotent/restartable** (only unprocessed records are picked up), so a failed/partial run can simply be re-run.
