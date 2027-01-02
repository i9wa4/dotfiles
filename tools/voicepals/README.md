# VoicePals

[![VoicePals sends a voice command to PanePals](brand/social-preview.png)](brand/)

Press and hold the iPhone Action Button to dictate a message to PanePals.
Shortcuts reads incoming Slack notifications aloud unless Do Not Disturb
is on. Neither shortcut uses Apple Intelligence.

This setup uses iOS 27 and a private Slack channel named `#voicepals-demo`.
If you use a different channel, change the webhook destination and the
notification filter together.

## 1. Set up Slack

1. Complete the
   [PanePals Slack setup](https://github.com/i9wa4/tmux-panepals/blob/main/docs/setup/slack.md).
   Confirm that PanePals replies to a direct mention in the channel.
2. [Create VoicePals in Slack](https://api.slack.com/apps?new_app=1&manifest_json=%7B%22display_information%22%3A%7B%22name%22%3A%22VoicePals%22%7D%2C%22features%22%3A%7B%22bot_user%22%3A%7B%22display_name%22%3A%22VoicePals%22%7D%7D%2C%22oauth_config%22%3A%7B%22scopes%22%3A%7B%22bot%22%3A%5B%22incoming-webhook%22%5D%7D%7D%7D)
   in the same workspace. For manual setup, open
   [Your Apps](https://api.slack.com/apps), select
   **Create New App → From an app manifest**, choose the workspace
   and paste this YAML.

```yaml
display_information:
  name: VoicePals
features:
  bot_user:
    display_name: VoicePals
oauth_config:
  scopes:
    bot:
      - incoming-webhook
```

3. Review the manifest and select **Create**. VoicePals only posts
   messages. Leave user scopes, event subscriptions and Socket Mode off.
4. Open **OAuth & Permissions → Install to Workspace**. Select
   `#voicepals-demo` and authorize access.
5. Open **Incoming Webhooks** and enable **Activate Incoming Webhooks**
   if needed. Under **Webhook URLs for Your Workspace**, copy the URL
   for `#voicepals-demo`. If missing, select **Add New Webhook to Workspace**
   and authorize the same channel.
6. In Slack, open the **PanePals** bot profile and select
   **More → Copy member ID**. Use the receiving bot's ID here.
7. Allow Slack notifications on the iPhone. In Slack, open the channel's
   notification settings and enable mobile notifications for all new messages.

Keep the VoicePals webhook URL private. Anyone with it can post to the
channel. Remove it before sharing the shortcut or a screenshot.

## 2. Post a voice command

In **Shortcuts**, create `Post #voicepals-demo` and add these actions in order.

1. **Play Sound**. Leave the input empty for the start cue.
2. **Dictate Text**. Choose your spoken language.
3. **Get Contents of URL**. Paste the VoicePals webhook URL, expand the
   action and set **Method → POST** and **Request Body → JSON**.
   Select **Add new field → Text** and enter `text` as the key.
4. In the value, type `<@PANEPALS_MEMBER_ID>` using the member ID from
   step 1.6. Add a space, then tap **Select Variable** and choose
   **Dictated Text** from the second action.

For example, saying “Report progress” should produce a request like this.

```json
{"text": "<@U0123456789> Report progress"}
```

Run the shortcut once to grant permissions and confirm that VoicePals
posts a clickable PanePals mention followed by the original transcription.

## 3. Assign the Action Button

Open **Settings → Action Button**, swipe to **Shortcut**, tap
**Choose a Shortcut** and select `Post #voicepals-demo`. If you renamed
the shortcuts, choose the one containing **Dictate Text**.

## 4. Read Slack notifications aloud

Create `Dictate #voicepals-demo` in **Shortcuts**. Open **Edit → Automation**
and choose **Notification**. Set the app to **Slack**, add the filter
**Subtitle → contains → voicepals-demo** and select **Run Immediately**.

Add these actions in order.

1. **Get Current Focus**.
2. **If** the current Focus's **Name** is `Do Not Disturb`
   (`おやすみモード` in Japanese), leave the branch empty.
3. Under **Otherwise**, add both actions below.
   - **Make Spoken Audio from Text**. Select the trigger's
     **Notification** variable as input.
   - **Play Sound**. Use the audio from the previous action.
4. **End If**.

Generating audio before playback reduced volume spikes when a notification
arrived during dictation. The shortcut reads the notification as delivered
by iOS, so it can miss text omitted from the preview.

## 5. Test the round trip

1. Turn off Do Not Disturb and leave Slack in the background. Press and
   hold the Action Button, wait for the cue and ask for a progress report.
2. Check that VoicePals posted the request and that PanePals replied.
   A successful webhook post alone only confirms delivery to Slack.
3. Confirm that the iPhone reads the reply aloud. If it stays silent,
   check that a Slack notification arrived and its subtitle includes
   `voicepals-demo`.
4. Turn on Do Not Disturb and repeat. The request should still post,
   and the reply should stay silent.
