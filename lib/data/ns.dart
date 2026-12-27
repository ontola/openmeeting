/// The URLs of the OpenMeeting ontology (`ontology/openmeeting.json`) and the
/// Atomic ones it builds on.
library;

/// Atomic classes and properties OpenMeeting reuses.
abstract final class AtomicNs {
  static const meeting = 'https://atomicdata.dev/classes/Meeting';

  /// The recordings of the meeting's call, written by the shared call when
  /// someone records it: JSON `[{mediaUrl, transcriptUrl?, startedAt,
  /// endedAt?}]` (times in Unix milliseconds).
  static const meetingRecordings =
      'https://atomicdata.dev/properties/meetingRecordings';
  static const meetingEndedAt =
      'https://atomicdata.dev/properties/meetingEndedAt';

  /// The drive a resource is in, stamped on it by Atomic. The server derives
  /// it from the parent whenever a commit touches `parent` or `drive`.
  static const drive = 'https://atomicdata.dev/properties/drive';

  /// The plain text in a `File`, for searching; the pages of a PDF are apart
  /// by a form feed. Empty when the file was read and has no text.
  static const textContent = 'https://atomicdata.dev/properties/textContent';

  /// A publication feed: atomic-server numbers the records of its entries
  /// and serves them at `/sync-feed/{id}` (snapshot and feed by cursor).
  static const feed = 'https://atomicdata.dev/classes/Feed';
  static const feedEntry = 'https://atomicdata.dev/classes/FeedEntry';

  /// On a feed entry: its current record (JSON).
  static const feedRecord = 'https://atomicdata.dev/properties/feedRecord';

  /// On a feed: JSON the server adds to its service document.
  static const feedDescription =
      'https://atomicdata.dev/properties/feedDescription';
}

/// Atomic Canvas (`atomicdata.dev/ontology/canvas`): the drawings of the data
/// browser. A PDF page's annotations are one canvas, so the same strokes
/// open in the web canvas.
abstract final class CanvasNs {
  static const canvas = 'https://atomicdata.dev/ontology/canvas/Canvas';

  /// JSON array of elements: `{color, width, path: [[x, y]], kind?, text?,
  /// size?}`; see `CanvasStroke`.
  static const strokeData = 'https://atomicdata.dev/ontology/canvas/strokeData';
  static const dateEdited = 'https://atomicdata.dev/ontology/canvas/dateEdited';
}

const _c = 'https://openmeeting.nl/ns/classes/';
const _p = 'https://openmeeting.nl/ns/properties/';

/// OpenMeeting classes.
abstract final class OmClass {
  static const gremium = '${_c}Gremium';
  static const agendaItem = '${_c}Agendapunt';
  static const document = '${_c}Stuk';
  static const vote = '${_c}Stemming';
  static const ballot = '${_c}Stem';
  static const comment = '${_c}Opmerking';
  static const member = '${_c}Raadslid';

  /// A claim (Koppeling) under a member card: whoever opens the invite for
  /// it lands in its `write` list, and the clerk links that agent to the
  /// card. See join.dart.
  static const claim = '${_c}Koppeling';

  /// Why a meeting, agenda item or document is geheim, for the register.
  static const secrecyRecord = '${_c}Geheimhouding';

  /// Something a clerk did, for the log.
  static const logEntry = '${_c}Logregel';

  /// A video or audio registration of a meeting (ORI `Recording`), under
  /// that meeting. The media stay at the supplier; we keep the URLs, the
  /// chapters per agenda item and the transcript.
  static const recording = '${_c}Opname';

  /// A themadossier: what the council did on one subject, across meetings and
  /// years. Its parts are [dossierEntry] resources under it; a Dossier under
  /// a Dossier is a sub-theme.
  static const dossier = '${_c}Dossier';

  /// One part of a dossier: a link ([OmProp.about]) to a meeting, agenda item
  /// or document, or an event of its own with a date and perhaps a web
  /// address.
  static const dossierEntry = '${_c}Dossieronderdeel';

  /// Something the college promised the council (toezegging), under the agenda
  /// item where it was said.
  static const commitment = '${_c}Toezegging';

  /// Written questions to the college (schriftelijke vragen), in a folder of
  /// the council drive: they need no meeting. The letter and the answer are
  /// documents under it.
  static const question = '${_c}SchriftelijkeVraag';

  /// A subject on the long-term agenda (langetermijnagenda) that has no
  /// agenda item yet.
  static const planned = '${_c}PlanningOnderwerp';
}

/// OpenMeeting properties.
abstract final class OmProp {
  /// The identifier of the same thing in Open Raadsinformatie /
  /// OpenBesluitvorming (`ori_identifier`), kept on import and export.
  static const oriIdentifier = '${_p}oriIdentifier';

  // Gremium
  static const gremiumKind = '${_p}gremiumKind';
  static const members = '${_p}members';
  static const color = '${_p}color';

  /// JSON: `[{name, kind, description?, items?: [...]}]`, the agenda a new
  /// meeting of this gremium starts with.
  static const standardAgenda = '${_p}standardAgenda';

  // Raadslid (a person card; agent links to the signing Agent)
  static const agent = '${_p}agent';
  static const party = '${_p}party';
  static const role = '${_p}role';

  /// What the person is for rights: one or more of `griffie`, `raadslid`,
  /// `college` and `fractie`, with a space between, or `geen` (see
  /// `MemberAccess` in rights.dart). Without it the app guesses from [role].
  static const access = '${_p}access';

  // Vergadering (on an Atomic Meeting)
  static const gremium = '${_p}gremium';
  static const startsAt = '${_p}startsAt';
  static const endsAt = '${_p}endsAt';
  static const location = '${_p}location';

  /// Who takes part, when that is not simply the members of the gremium.
  /// They are the readers of a geheim meeting; else it gives nobody rights.
  static const participants = '${_p}participants';

  /// What it is on the calendar: `aankondiging` or `evenement`. Without it,
  /// a meeting with an agenda.
  static const calendarKind = '${_p}calendarKind';

  /// Whether members can sign up for it.
  static const signUp = '${_p}signUp';

  /// On a member's claim: what they signed up for.
  static const attends = '${_p}attends';

  /// Only `geannuleerd` is stored; gepland and gehouden follow from
  /// meetingEndedAt.
  static const meetingStatus = '${_p}meetingStatus';

  /// When the clerk published the agenda. A meeting is a concept while it is
  /// in the [conceptDrive]; this only says since when it is not.
  static const publishedAt = '${_p}publishedAt';

  /// On a document: the clerk keeps it back. It stays in the [conceptDrive]
  /// when its meeting is published, until it is published by itself.
  static const heldBack = '${_p}heldBack';

  // Geheimhouding
  /// On what is geheim: since when. On its record too, where the clerk can
  /// correct it.
  static const secrecySince = '${_p}secrecySince';
  static const secrecyGround = '${_p}secrecyGround';
  static const secrecyReason = '${_p}secrecyReason';
  static const secrecyBy = '${_p}secrecyBy';
  static const secrecyUntil = '${_p}secrecyUntil';
  static const secrecyEndsWhen = '${_p}secrecyEndsWhen';
  static const secrecyLiftedAt = '${_p}secrecyLiftedAt';

  // Agendapunt
  static const itemNumber = '${_p}itemNumber';
  static const itemKind = '${_p}itemKind';
  static const decision = '${_p}decision';

  /// The agenda items that were merged into this one. They are gone;
  /// comments and drafts of others still point at them, and are shown here.
  static const mergedFrom = '${_p}mergedFrom';

  /// The documents of another agenda that are on this one too. On the item or
  /// meeting, not on the document: whoever reads the document may not know of
  /// a concept or closed meeting.
  static const linkedDocuments = '${_p}linkedDocuments';

  /// ODS-like confidentiality of a meeting, agenda item or document: `openbaar`
  /// (default), `besloten` or `geheim`. See [Secrecy].
  static const secrecy = '${_p}secrecy';

  /// On a besloten or geheim document that lives in its own drive (not
  /// under its agenda item): the agenda item it belongs to.
  static const agendaItem = '${_p}agendaItem';

  /// On the council drive: the drive for besloten documents, read by the
  /// clerks, the council members and the college.
  static const confidentialDrive = '${_p}confidentialDrive';

  /// On the council drive: the drive with the meetings the clerks prepare,
  /// read by the clerks only. Publishing moves a meeting out of it.
  static const conceptDrive = '${_p}conceptDrive';

  /// On the council drive: the feed (an Atomic `Feed`) in which the clerk
  /// publishes what is openbaar for inwoners and OpenBesluitvorming, in its
  /// own drive that everyone may read.
  static const publicationFeed = '${_p}publicationFeed';

  /// On a feed entry: which item it publishes (`<resourceType>|<id>`).
  static const feedKey = '${_p}feedKey';

  /// On a feed entry of a document: the copy of its file in the publication
  /// drive, and the file it was copied from.
  static const publishedFile = '${_p}publishedFile';
  static const publishedFrom = '${_p}publishedFrom';

  /// On a publication feed: the items taken out of its history with a
  /// redact (`<resourceType>|<id>`), which are never published again.
  static const redactedKeys = '${_p}redactedKeys';

  /// On the council drive: the drives for geheim documents, one per set of
  /// readers (each read by those readers and the clerks). Opaque ids; who
  /// cannot read one sees nothing of it.
  static const geheimDrives = '${_p}geheimDrives';

  /// On the council drive: the folder of templates the clerk keeps (motions,
  /// amendments), which every member reads and copies from.
  static const templatesFolder = '${_p}templatesFolder';

  /// On a geheim gremium: its own drive, readable by its members only, which
  /// holds the gremium itself, its meetings, agendas, documents and comments.
  static const gremiumDrive = '${_p}gremiumDrive';

  /// On a member card: the drives of the geheim gremia the member is in, so
  /// the app knows which drives to load. Only opaque drive ids; their names
  /// and contents are in the drives themselves.
  static const secretDrives = '${_p}secretDrives';

  // Opname (ORI Recording)
  /// `video` or `audio`.
  static const mediaType = '${_p}mediaType';

  /// The seekable stream (HLS), what a timestamp link plays.
  static const streamUrl = '${_p}streamUrl';

  /// The plain file (mp4/mp3); plays from the start in most players.
  static const mediaUrl = '${_p}mediaUrl';

  /// The supplier's own player page.
  static const playerUrl = '${_p}playerUrl';
  static const durationSeconds = '${_p}durationSeconds';

  /// `asr` (speech recognition) or `corrected`.
  static const transcriptKind = '${_p}transcriptKind';

  /// JSON: `[{start, end?, title, item?, ori?}]`, a chapter per agenda item;
  /// `item` is the Atomic agenda item, `ori` its ORI id.
  static const chapters = '${_p}chapters';

  /// JSON: `[{start, end, text}]`, the transcript in blocks.
  static const segments = '${_p}segments';

  /// JSON: `[{start, end?, name, member?}]`, who has the floor from when;
  /// `member` is the person's member card. Marked by the clerk.
  static const speakers = '${_p}speakers';

  /// Subtitles as a WebVTT file, for a recording without [segments] (our own
  /// recordings: written on the LiveKit box after the meeting).
  static const transcriptUrl = '${_p}transcriptUrl';

  /// `live` while a broadcast of ours runs, `ended` once it stopped. Absent
  /// on a recording that was never live.
  static const broadcast = '${_p}broadcast';

  /// When our recording started (Unix ms): time 0 on its timeline, so a mark
  /// set during the broadcast lands where the viewers see it.
  static const recordedFrom = '${_p}recordedFrom';

  /// The id the recording service stops it by; only its starter can.
  static const egressId = '${_p}egressId';

  /// Seconds: where the recording begins and ends after cutting. The file
  /// stays whole; the player keeps to it.
  static const clipStart = '${_p}clipStart';
  static const clipEnd = '${_p}clipEnd';

  /// JSON `[{start, end}]` in seconds: stretches cut out, which the player
  /// skips (a break, a closed session).
  static const cuts = '${_p}cuts';

  // Stuk
  static const documentUrl = '${_p}documentUrl';

  /// The uploaded PDF: an Atomic `File` (a BLAKE3 blob) under the document.
  static const file = '${_p}file';
  static const docKind = '${_p}docKind';
  static const pages = '${_p}pages';

  // Zaaksysteem
  /// On an agenda item: the case (zaak) it belongs to, by its URL in the Zaken
  /// API and the number people know it by.
  static const caseUrl = '${_p}caseUrl';
  static const caseNumber = '${_p}caseNumber';

  /// On a document: the same one in the case system, by its URL in the
  /// Documenten API, and which version of it this is.
  static const caseDocument = '${_p}caseDocument';
  static const caseDocumentVersion = '${_p}caseDocumentVersion';

  /// The File that is the same as that version. With another file the document
  /// was changed here since.
  static const caseFile = '${_p}caseFile';

  // Stemming, Stem
  static const about = '${_p}about';
  static const openedAt = '${_p}openedAt';
  static const closedAt = '${_p}closedAt';
  static const voteResult = '${_p}voteResult';
  static const cancelledAt = '${_p}cancelledAt';

  /// `aangenomen`, `verworpen` or `staken`; see [VoteOutcome].
  static const voteOutcome = '${_p}voteOutcome';

  /// True for a vote the clerk entered afterwards (held by hand or on the
  /// room's voting system), not cast in the app.
  static const manual = '${_p}manual';
  static const voter = '${_p}voter';
  static const choice = '${_p}choice';

  // Opmerking
  static const body = '${_p}body';
  static const author = '${_p}author';
  static const postedAt = '${_p}postedAt';

  /// On a log entry: what it is about, as it was called then.
  static const aboutName = '${_p}aboutName';

  // Annotaties: a Canvas with [about] (the document), [page] and [author].
  static const page = '${_p}page';

  /// On my member card: my own drive for personal annotations, which only I
  /// can read.
  static const notesDrive = '${_p}notesDrive';

  /// On my claim: the drives I share notes in with people I picked
  /// ([NoteGroup]).
  static const groupDrives = '${_p}groupDrives';

  /// On my notes drive or my fractie's: the documents kept at hand.
  static const savedDocs = '${_p}savedDocs';

  // Settings of the council, on its drive
  static const welcomeText = '${_p}welcomeText';
  static const learningUrl = '${_p}learningUrl';

  /// On the council drive: its logo (a File) and its own colour (`#RRGGBB`).
  static const logo = '${_p}logo';
  static const brandColor = '${_p}brandColor';

  /// On a member card: a File with their photo.
  static const photo = '${_p}photo';

  /// `uit` when members get no button to save documents as a file.
  static const downloads = '${_p}downloads';

  // Dossier
  /// The words ([SearchQuery] syntax) the app suggests new parts with; without
  /// them it uses the dossier's name.
  static const searchTerms = '${_p}searchTerms';

  /// On a file: the version of the document it took the place of, and when.
  static const previousFile = '${_p}previousFile';
  static const replacedAt = '${_p}replacedAt';

  /// On what is still a concept: the dossier it goes in once published. The
  /// dossier itself is for the whole council, so it says nothing before that.
  static const plannedDossier = '${_p}plannedDossier';

  /// When an event in a dossier took place.
  static const eventDate = '${_p}eventDate';

  // Afhandeling, of a Toezegging or a motion (a Stuk) that was carried.
  /// `open`, `loopt` or `afgedaan`; see `FollowUpStatus`.
  static const followUpStatus = '${_p}followUpStatus';

  /// The day by which it should be done.
  static const dueDate = '${_p}dueDate';

  /// The member card of who carries it out (the portefeuillehouder).
  static const responsible = '${_p}responsible';

  /// How it stands, or how it was settled.
  static const followUpNote = '${_p}followUpNote';

  /// When it was settled.
  static const settledAt = '${_p}settledAt';

  /// On a motion, amendment or question: the member cards of who submitted it.
  static const submitters = '${_p}submitters';

  /// When written questions were submitted.
  static const submittedAt = '${_p}submittedAt';

  // Langetermijnagenda
  /// The month a subject is planned for, as its first day.
  static const plannedFor = '${_p}plannedFor';

  /// What the council does with it then: `besluit`, `bespreking` or
  /// `informatie`; see `PlanKind`.
  static const planKind = '${_p}planKind';
}
