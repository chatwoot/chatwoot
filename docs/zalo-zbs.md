# Zalo ZBS template messages

ZBS Template Message (formerly ZNS) lets a Zalo OA inbox send approved templates to a customer's
phone number. miConnect calls the Zalo API directly with the access token of the Zalo OA inbox, so
each OA is billed on its own ZBS account. No ZNS partner is involved.

## Business setup (done once per OA, outside miConnect)

1. Link a ZBS account to the Zalo app the OA authorized (oa.zalo.me → Quản lý → Quản lý liên kết →
   Tài khoản ZBS đã liên kết) and top it up. Until this is done every send fails with Zalo error -136.
2. Grant the app the permission groups "Gửi tin qua số điện thoại" and "Quản lý Message Template".
3. In the Zalo developer console, subscribe the app webhook to "Nhận sự kiện gửi tin qua SĐT", so
   delivery receipts (`user_received_message`) reach `/webhooks/zalo_oa`.
4. Create templates in the ZBS account and wait for approval. Development mode sends only reach the
   phones of app or OA admins.

## Using it in miConnect

- **Sync templates:** open "Send ZBS template" on a contact and press "Sync templates". Only
  approved (ENABLE) templates are kept, with their parameters, tag and price.
- **Send by hand:** the "Send ZBS template" button on the contact page, or the paper-plane icon in a
  conversation's contact panel. The message is stored in the contact's Zalo OA conversation; a Zalo
  error marks it failed with a readable reason.
- **Campaigns:** Campaigns → Zalo ZBS. Parameters accept liquid such as `{{contact.name}}`. A
  campaign only starts between 07:00 and 22:00 Vietnam time (Zalo rejects night sends, error -133).
- **Automation:** the "Send Zalo ZBS template" action sends to the conversation's contact through the
  chosen Zalo OA inbox. Parameters accept `{{contact.*}}` and `{{conversation.*}}`.
- **Ready-made templates:** Campaigns → Zalo ZBS templates lists the templates Tekomi wrote for every
  account (`config/zbs_template_presets.yml`: appointment, order, progress, payment request, completion
  and warranty, periodic reminder, service rating, thank-you voucher, quote). Accounts cannot write
  their own template text in miConnect. "Use this template" asks only for what belongs to the unit: the
  logo (light and dark PNG, 400×96) or a 16:9 image, where each button leads, the bank account of the
  payment template and the voucher name and condition. The server builds the template from the preset,
  so the API accepts nothing else. "Submit to Zalo" uploads it under the inbox's OA through Zalo's
  create-template API (100 requests per day); Zalo's verdict arrives on the `change_template_status`
  webhook. A rejected template shows the reason and can be resubmitted; an approved one is synced and
  appears wherever a ZBS template is picked. The app webhook needs "Nhận sự kiện quản lý Message
  Template". To add or change a ready-made template, edit the YAML file (and its name and description
  under `ZBS_DESIGNER.PRESETS` in `zbsTemplates.json`) and deploy.
- **Templates made in the ZBS account:** templates a unit creates directly in its ZBS account are still
  synced and can be sent from miConnect as usual.
- **Customer answers:** when a customer taps a quick-response button or submits a rating on a template
  sent from miConnect, the answer appears in that conversation as their reply to the template
  (webhooks `user_click_response_button` and `user_feedback`, permission "Nhận sự kiện quản lý Message
  Template").
- **Usage report:** Campaigns → Zalo ZBS usage shows, per template and month, the messages by status
  and an estimated cost (messages Zalo accepted × template price at send time).

## API for external systems (for example Perfex CRM)

Authenticate with an agent's access token (Profile settings → Access token):

```bash
curl -X POST "https://<host>/api/v1/accounts/<account_id>/inboxes/<zalo_oa_inbox_id>/zbs_messages" \
  -H "api_access_token: <token>" -H "Content-Type: application/json" \
  -d '{"phone_number": "0912345678", "name": "Nguyen Van A", "template_id": "<zbs template id>",
       "template_data": {"customer_name": "Nguyen Van A", "order_code": "DH001"}}'
```

- `phone_number` may be `09…`, `84…` or `+84…`. The contact with that number is used, or created.
  Pass `contact_id` instead when the caller already knows the miConnect contact.
- The response is `201 {"message_id": …, "conversation_id": …}`. The send itself happens a moment
  later; its status (sent, delivered, failed with the Zalo reason) is on the message.
- Validation problems (no such template, invalid phone) return `422 {"error": "…"}`.
- `GET …/inboxes/<id>/zbs_templates` lists the synced templates and their parameter names.

## Customer replies

Zalo does not link a template sent by phone to the customer's Zalo user id, and a reply arrives
under that user id only. miConnect joins them when the customer's phone becomes known through the
documented sources:

- the phone the user shared with the OA (`shared_info` on the user detail API), read on their first
  message, which then lands in the conversation the template was sent in;
- the `user_submit_info` event (the request-info card, `ZALO_OA_REQUEST_USER_INFO_*` settings): the
  contact the template went to is merged into the Zalo user's contact and its conversations move to
  the user's Zalo thread.

Without either, a reply opens a new conversation under a new contact, which an agent can merge.

## Zalo OA followers and tags

- A user who follows the OA becomes a contact right away (name and avatar from Zalo); follow and unfollow
  are recorded per OA and shown as "Zalo OA follower" in the conversation's contact panel.
- A contact new to miConnect gets the OA tags Zalo reports for them as labels. OA tags may contain spaces
  and capitals, labels may not, so "Khách VIP" becomes the label `khách_vip`; the original name is kept so
  the label is pushed back under it.
- Labels an agent adds to or removes from a contact are pushed to the user's OA tags (the app needs
  "Quản lý thông tin OA"). Tags changed through the OA Open API by another app arrive on the
  `add_user_to_tag` / `remove_user_from_tag` webhooks and update the labels; tags edited by hand in the OA
  manager produce no webhook, so they are only read when the contact is first created.

## Zalo OA group chats (GMF)

Zalo offers group chats only to verified OAs on the Advanced or Premium package; each group uses one group
package (10, 50 or 100 members) from the OA's quota. The app needs the group management permission and
the "Nhận sự kiện Quản lý Nhóm Chat - GMF" webhook events.

- A group is one contact keyed `group:<group_id>` (like Zalo personal groups), so its conversation is listed
  under Group chats. Members' messages arrive there prefixed with the member's name; agents reply in the
  group (`POST /v3.0/oa/group/message`). Group messages have no consultation window.
- Members joining or leaving (`user_join_group`, `user_out_group`) show as activity lines.
- Settings → Inboxes → the Zalo OA inbox → Zalo groups lists the OA's groups with their invite links and
  creates a group from a free group package with contacts who chat through the OA (at least one an OA admin).
- Not built yet: inviting or removing members of an existing group, group renames and deletions arriving
  by webhook, and quoting a message in a group reply.
