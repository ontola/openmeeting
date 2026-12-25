import 'dart:async';
import 'dart:convert';

import 'package:atomic_sync/atomic_sync.dart';
import 'package:http/http.dart' as http;

import 'council.dart';
import 'models.dart';
import 'ns.dart';
import 'ori.dart';

/// Publishing for inwoners: what is openbaar, as a feed that follows ODS
/// Open Raadsinformatie "event polling" 0.0.3 (VNG-Realisatie/
/// ODS-Open-Raadsinformatie, branch `feature/uitbreiden-dossiers`, 06d0bb0).
///
/// The feed is an Atomic `Feed` in a drive of its own that everyone may
/// read. Each published Vergadering, Agendapunt and Informatieobject is one
/// `FeedEntry` holding its current record; atomic-server numbers every
/// change and serves `/sync-feed/{id}` (service document), `/snapshot` and
/// `/feed?cursor=`. OpenBesluitvorming and anyone else read it from there.
///
/// Only what [Council.exportable] lets out goes in: no concepts, besloten or
/// geheim items, fractie meetings, or what came from openbesluitvorming.nl.
/// What stops being openbaar gets a `delete` (`niet_langer_openbaar`).
abstract final class Ods {
  /// TOOI Woo-informatiecategorie "vergaderstuk decentrale overheid".
  static const vergaderstuk = 'c_db4862c3';

  /// TOOI organisation codes: gemeente, provincie, waterschap.
  static final organisatiecode = RegExp(r'^(gm\d{4}|pv\d{2}|ws\d{4})$');

  static String keyOf(String resourceType, String id) => '$resourceType|$id';

  /// Every record the feed should hold now, by [keyOf]. [fileOf] gives the
  /// public download address of a document's file, if it has one.
  static Map<String, Map<String, Object?>> records(
    Council c, {
    required String organisatiecode,
    String? Function(Doc)? fileOf,
  }) {
    final name = c.resource(c.drives.council)?.getString(Props.name) ?? '';
    final organisatie = switch (organisatiecode.substring(0, 2)) {
      'pv' => {'provincie': organisatiecode, 'naam': name},
      'ws' => {'waterschap': organisatiecode, 'naam': name},
      _ => {'gemeente': organisatiecode, 'naam': name},
    };
    final out = <String, Map<String, Object?>>{};
    void put(String type, String id, Map<String, Object?> data) {
      out[keyOf(type, id)] = {
        'op': 'upsert',
        'resourceType': type,
        'resource': {
          'organisatiecode': organisatiecode,
          'bronidentificatie': id
        },
        'data': {
          'bronidentificatie': id,
          'dossiertype': type.toLowerCase(),
          'organisatie': organisatie,
          ...data,
        },
      };
    }

    Map<String, String> ref(String id) => {'bronidentificatie': id};
    final docMeetings = <String, Set<String>>{};
    final docItems = <String, Set<String>>{};
    final docs = <String, Doc>{};

    for (final m in c.meetings) {
      if (!_publishable(c, m.r)) continue;
      final g = c.gremium(m.gremium);
      final mid = Ori.idOf(m);
      final items = [
        for (final i in c.agenda(m.subject))
          if (_publishable(c, i.r)) i
      ];
      put('Vergadering', mid, {
        'naam': m.name,
        'geplandeaanvang': _time(m.startsAt),
        if (m.endsAt != null) 'geplandeeinde': _time(m.endsAt!),
        'geplandedatum': _date(m.startsAt),
        if (m.location.isNotEmpty) 'locatie': m.location,
        'vergaderstatus': switch (m.state) {
          MeetingState.cancelled => 'geannuleerd',
          MeetingState.ended => 'gehouden',
          MeetingState.planned => 'gepland',
        },
        if (m.description.isNotEmpty) 'vergadertoelichting': m.description,
        if (g != null)
          'georganiseerddoorgremium': {
            'gremiumidentificatie': Ori.idOf(g),
            'gremiumnaam': g.name,
          },
        'agendapunten': [
          for (final i in items)
            if (c.meeting(i.parent) != null) ref(Ori.idOf(i))
        ],
      });
      for (final i in items) {
        final parent = c.item(i.parent);
        final iid = Ori.idOf(i);
        put('Agendapunt', iid, {
          'agendapuntnaam': i.name,
          'vergadering': ref(mid),
          if (parent != null) 'hoofdagendapunt': ref(Ori.idOf(parent)),
          if (i.description.isNotEmpty) 'omschrijving': i.description,
          if (i.number.isNotEmpty) 'volgnummer': i.number,
          'geplandvolgnummer': '${i.sortOrder}',
          if (i.kind == ItemKind.kop) 'tussenkop': i.name,
          'indicatiehamerstuk': i.kind == ItemKind.hamerstuk,
          'indicatiebesloten': false,
          'subagendapunten': [
            for (final sub in items)
              if (sub.parent == i.subject) ref(Ori.idOf(sub))
          ],
        });
        for (final d in c.docs(i.subject)) {
          if (!_publishable(c, d.r)) continue;
          docs[d.subject] = d;
          (docItems[d.subject] ??= {}).add(iid);
          (docMeetings[d.subject] ??= {}).add(mid);
        }
      }
      for (final d in c.docs(m.subject)) {
        if (!_publishable(c, d.r)) continue;
        docs[d.subject] = d;
        (docMeetings[d.subject] ??= {}).add(mid);
      }
    }

    for (final d in docs.values) {
      final file = fileOf?.call(d);
      final info = c.fileOf(d);
      final page = file ?? (d.url.isNotEmpty ? d.url : null);
      final submitted = d.time(OmProp.submittedAt) ??
          d.time(Props.createdAt) ??
          c.meetingOfDoc(d)?.startsAt;
      put('Informatieobject', Ori.idOf(d), {
        'titel': d.name,
        // Required: the page about the document. Ours is the file itself.
        if (page != null) 'webpaginalink': page,
        if (file != null) 'bestandsurl': file,
        if (file != null && info != null && info.mimetype.isNotEmpty)
          'formaat': info.mimetype,
        if (file != null && info != null && info.size > 0) 'omvang': info.size,
        'wooinformatiecategorie': vergaderstuk,
        if (submitted != null) 'datumingediend': _date(submitted),
        'informatieobjecttype': d.kind.name,
        if (d.description.trim().isNotEmpty)
          'omschrijving': d.description.trim(),
        'taal': 'nl',
        'vergaderingen': [for (final m in docMeetings[d.subject]!) ref(m)],
        'agendapunten': [
          for (final i in docItems[d.subject] ?? const <String>{}) ref(i)
        ],
      });
    }
    return out;
  }

  /// Openbaar, for the council (no fractie), not held back, and made here:
  /// what came from openbesluitvorming.nl is there already.
  static bool _publishable(Council c, Resource r) {
    if (!c.exportable(r)) return false;
    if (r.getString(OmProp.oriIdentifier)?.isNotEmpty ?? false) return false;
    if (r.isA(OmClass.document) && Doc(r).heldBack) return false;
    return true;
  }

  static String _time(DateTime t) => t.toUtc().toIso8601String();
  static String _date(DateTime t) =>
      t.toIso8601String().substring(0, 10); // the local calendar day

  /// Two records are the same publication.
  static bool same(Object? a, Object? b) =>
      jsonEncode(_sorted(a)) == jsonEncode(_sorted(b));

  static Object? _sorted(Object? v) => switch (v) {
        Map m => {
            for (final k in (m.keys.map((k) => '$k').toList()..sort()))
              k: _sorted(m[k])
          },
        List l => [for (final x in l) _sorted(x)],
        _ => v,
      };
}

/// What [Publication.sync] did.
class SyncResult {
  const SyncResult({this.written = 0, this.withdrawn = 0});
  final int written;
  final int withdrawn;
  bool get changed => written + withdrawn > 0;
}

/// What the clerk writes for the public page (`publiek/`): a text above the
/// meetings and the address for questions.
typedef PublicPage = ({String text, String contact});

/// The council's publication feed: setting it up, and keeping it in line
/// with what is openbaar. Only the clerk writes it.
class Publication {
  Publication(this.c, {this.ping});
  final Council c;

  /// Tells a reader that the feed has news; carries no data, so a missed
  /// one costs a poll interval, nothing more. Gets the feed's address.
  final Future<void> Function(String feedUrl)? ping;

  Store get store => c.store;

  Future<Resource?> _feed() async {
    final council = await store.getResource(c.drives.council);
    final feed = council.getLink(OmProp.publicationFeed);
    return feed == null ? null : store.getResourceOrNull(feed);
  }

  /// The organisation code of the published feed, or null when the council
  /// does not publish.
  Future<String?> organisatiecode() async {
    final feed = await _feed();
    final description = feed?.getJson(AtomicNs.feedDescription);
    if (description is! Map) return null;
    final orgs = description['organisaties'];
    if (orgs is! List || orgs.isEmpty) return null;
    final first = orgs.first;
    return first is Map ? '${first['organisatiecode']}' : null;
  }

  /// Where a reader finds the feed: the service document on [server]
  /// (atomic-server's origin).
  Future<String?> serviceUrl(String server) async {
    final feed = await _feed();
    if (feed == null) return null;
    final id = feed.subject.replaceFirst('did:ad:', '');
    return '${server.replaceAll(RegExp(r'/+$'), '')}/sync-feed/$id';
  }

  /// The key in the feed's description that the public page (`publiek/`)
  /// reads: `kleur`, `logo`, `tekst` and `contact`. Not part of ODS; other
  /// readers skip it.
  static const pageKey = 'publiekspagina';

  static Map<String, Object?> _descriptionOf(Resource? feed) =>
      switch (feed?.getJson(AtomicNs.feedDescription)) {
        final Map m => {for (final e in m.entries) '${e.key}': e.value},
        _ => {},
      };

  static Map<String, Object?> _pageOf(Map<String, Object?> description) =>
      switch (description[pageKey]) {
        final Map m => {for (final e in m.entries) '${e.key}': e.value},
        _ => {},
      };

  /// What the clerk wrote for the public page.
  Future<PublicPage> page() async {
    final page = _pageOf(_descriptionOf(await _feed()));
    return (
      text: '${page['tekst'] ?? ''}',
      contact: '${page['contact'] ?? ''}',
    );
  }

  /// Changes what the clerk wrote for the public page; an empty field goes.
  Future<void> setPage(PublicPage value) async {
    final contact = value.contact.trim();
    if (contact.isNotEmpty &&
        !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(contact)) {
      throw ArgumentError('Vul een e-mailadres in, zoals griffie@gemeente.nl.');
    }
    final feed = await _feed();
    if (feed == null) throw StateError('Start eerst met publiceren.');
    await _putPage(
        feed, {'tekst': value.text.trim(), 'contact': value.contact.trim()});
  }

  /// Merges [change] into the page's part of the description, and saves only
  /// when something differs. An empty or null value takes its key away.
  Future<void> _putPage(Resource feed, Map<String, String?> change) async {
    final description = _descriptionOf(feed);
    final page = _pageOf(description);
    for (final MapEntry(:key, :value) in change.entries) {
      (value ?? '').isEmpty ? page.remove(key) : page[key] = value;
    }
    if (Ods.same(page, _pageOf(description))) return;
    page.isEmpty ? description.remove(pageKey) : description[pageKey] = page;
    feed.setJson(AtomicNs.feedDescription, description);
    await feed.save();
  }

  /// Takes the council's colour and logo along to the public page. The logo
  /// is copied into the feed's drive, as the files of documents are.
  Future<void> _syncLook(Resource feed) async {
    final color = c.brandColor;
    final logo = c.logo;
    if (feed.getLink(OmProp.publishedFrom) != logo) {
      // Not on this device yet: the page keeps the logo it had.
      final copied = logo == null ? null : await _copyFile(feed, logo);
      if (logo == null || copied != null) {
        await _dropCopy(feed);
        if (copied != null) {
          feed.set(OmProp.publishedFrom, LinkValue(logo!));
          feed.set(OmProp.publishedFile, LinkValue(copied.$1));
        }
        await feed.save();
      }
    }
    final copy = feed.getLink(OmProp.publishedFile);
    final url = copy == null
        ? null
        : (await store.getResourceOrNull(copy))?.getString(Props.downloadUrl);
    await _putPage(feed, {
      'kleur': color == null ? null : showBrandColor(color),
      'logo': url == null ? null : _public(url),
    });
  }

  /// Starts publishing under [organisatiecode] (TOOI, such as `gm0342`), or
  /// changes the code. Makes the drive and the feed the first time.
  Future<Resource> start(String organisatiecode) async {
    final code = organisatiecode.trim().toLowerCase();
    if (!Ods.organisatiecode.hasMatch(code)) {
      throw ArgumentError(
          'Een organisatiecode is gm, pv of ws met cijfers, zoals gm0342.');
    }
    final council = await store.getResource(c.drives.council);
    final name = council.getString(Props.name) ?? 'Gemeente';
    var feed = await _feed();
    if (feed == null) {
      final drive = await store.createDrive('$name (openbaar)');
      final clerks = {...c.clerkAgents, c.me.agent}
          .where((a) => a.isNotEmpty)
          .toList()
        ..sort();
      drive.set(Props.read, [Props.publicAgent]);
      drive.set(Props.write, clerks);
      await drive.save();
      feed = store.newResource(
          parent: drive.subject,
          isA: [AtomicNs.feed],
          props: {Props.name: 'Raadsinformatie $name'});
      await feed.save();
      council.set(OmProp.publicationFeed, LinkValue(feed.subject));
      await council.save();
    }
    final page = _descriptionOf(feed)[pageKey];
    feed.setJson(AtomicNs.feedDescription, {
      if (page != null) pageKey: page,
      'rol': 'bronhouder',
      'organisaties': [
        {'organisatiecode': code, 'naam': name}
      ],
      'resourceTypes': ['Vergadering', 'Agendapunt', 'Informatieobject'],
      'licentie': 'https://creativecommons.org/publicdomain/zero/1.0/deed.nl',
    });
    await feed.save();
    return feed;
  }

  /// Writes what changed since the last sync: a new record for every item
  /// whose record differs, a `delete` for every item that is no longer
  /// openbaar. Does nothing when the council does not publish.
  Future<SyncResult> sync({String? server}) async {
    final feed = await _feed();
    final code = await organisatiecode();
    if (feed == null || code == null) return const SyncResult();
    await _syncLook(feed);

    final entries = <String, Resource>{};
    for (final s in await feed.childSubjects(limit: 1000000)) {
      final r = await store.getResourceOrNull(s);
      final key = r?.getString(OmProp.feedKey);
      if (r != null && key != null) entries[key] = r;
    }

    // Files are copied into the feed's drive, which the public reads; the
    // original stays where its audience reads it. Known copies by original.
    final copies = <String, (String, String)>{};
    for (final e in entries.values) {
      final from = e.getLink(OmProp.publishedFrom);
      final copy = e.getLink(OmProp.publishedFile);
      if (from == null || copy == null) continue;
      final url =
          (await store.getResourceOrNull(copy))?.getString(Props.downloadUrl);
      if (url != null) copies[from] = (copy, url);
    }
    final docs = {for (final d in c.allDocs) Ori.idOf(d): d};
    var records = Ods.records(c, organisatiecode: code);
    for (final value in records.values) {
      if (value['resourceType'] != 'Informatieobject') continue;
      final doc = docs[(value['resource'] as Map)['bronidentificatie']];
      final file = doc?.file;
      if (file == null || copies.containsKey(file)) continue;
      final copied = await _copyFile(feed, file);
      if (copied != null) copies[file] = copied;
    }
    records = Ods.records(c,
        organisatiecode: code,
        fileOf: (d) => switch (copies[d.file]) {
              (_, final url) => _public(url),
              null => null,
            });

    var written = 0;
    var withdrawn = 0;
    final redacted = _redacted(feed);
    records.removeWhere((key, _) => redacted.contains(key));
    for (final MapEntry(:key, :value) in records.entries) {
      final entry = entries[key] ??
          store.newResource(
              parent: feed.subject,
              isA: [AtomicNs.feedEntry],
              props: {OmProp.feedKey: key});
      entries[key] = entry;
      final doc = value['resourceType'] == 'Informatieobject'
          ? docs[(value['resource'] as Map)['bronidentificatie']]
          : null;
      final copy = copies[doc?.file];
      final same = Ods.same(entry.getJson(AtomicNs.feedRecord), value) &&
          (copy == null || entry.getLink(OmProp.publishedFile) == copy.$1);
      if (same) continue;
      entry.setJson(AtomicNs.feedRecord, value);
      if (copy != null && entry.getLink(OmProp.publishedFile) != copy.$1) {
        await _dropCopy(entry);
        entry.set(OmProp.publishedFrom, LinkValue(doc!.file!));
        entry.set(OmProp.publishedFile, LinkValue(copy.$1));
      }
      await entry.save();
      written++;
    }
    for (final MapEntry(:key, value: entry) in entries.entries) {
      if (records.containsKey(key)) continue;
      final had = entry.getJson(AtomicNs.feedRecord);
      if (had is! Map || had['op'] != 'upsert') continue;
      entry.setJson(AtomicNs.feedRecord, {
        'op': 'delete',
        'resourceType': had['resourceType'],
        'resource': had['resource'],
        'verwijderreden': 'niet_langer_openbaar',
      });
      await _dropCopy(entry);
      await entry.save();
      withdrawn++;
    }
    final result = SyncResult(written: written, withdrawn: withdrawn);
    if (result.changed && ping != null && server != null) {
      final url = await serviceUrl(server);
      if (url != null) {
        try {
          await ping!(url);
        } catch (_) {
          // A missed ping costs one poll interval.
        }
      }
    }
    return result;
  }

  /// Takes an item out of the feed's history altogether, for content that
  /// should never have been published (personal data). Readers remove it
  /// from their copies too. The order matters: the redact is written while
  /// the entry is still in the feed, and only then is the entry destroyed,
  /// which removes its own edit history and adds no row. The item is never
  /// published again.
  Future<bool> redact(String resourceType, String id) async {
    final feed = await _feed();
    if (feed == null) return false;
    final key = Ods.keyOf(resourceType, id);
    for (final s in await feed.childSubjects(limit: 1000000)) {
      final e = await store.getResourceOrNull(s);
      if (e?.getString(OmProp.feedKey) != key) continue;
      final had = e!.getJson(AtomicNs.feedRecord);
      if (had is! Map) return false;
      e.setJson(AtomicNs.feedRecord, {
        'op': 'redact',
        'resourceType': had['resourceType'],
        'resource': had['resource'],
        'verwijderreden': 'persoonsgegevens',
      });
      await _dropCopy(e);
      await e.save();
      final redacted = _redacted(feed)..add(key);
      feed.setJson(OmProp.redactedKeys, redacted.toList()..sort());
      await feed.save();
      await e.destroy();
      return true;
    }
    return false;
  }

  Set<String> _redacted(Resource feed) => switch (
          feed.getJson(OmProp.redactedKeys)) {
        final List<dynamic> keys => {for (final k in keys) '$k'},
        _ => <String>{},
      };

  /// Removes the public copy of an entry's file: a document that is no
  /// longer openbaar must not stay downloadable.
  Future<void> _dropCopy(Resource entry) async {
    final copy = entry.getLink(OmProp.publishedFile);
    if (copy == null) return;
    final r = await store.getResourceOrNull(copy);
    if (r != null) await r.destroy();
    entry.remove(OmProp.publishedFile);
    entry.remove(OmProp.publishedFrom);
  }

  /// Copies [file] into the feed's drive, under the feed. Returns the copy
  /// and its download address, or null while the bytes are not on this
  /// device. The blob is content-addressed, so the server stores it once.
  Future<(String, String)?> _copyFile(Resource feed, String file) async {
    final files = store.files;
    if (files == null) return null;
    final bytes = await files.readFile(file);
    final info = await store.getResourceOrNull(file);
    if (bytes == null || info == null) return null;
    final copy = await files.uploadFile(
        feed.subject,
        info.getString(Props.filename) ?? 'stuk',
        info.getString(Props.mimetype) ?? 'application/octet-stream',
        bytes);
    final url = (await store.getResource(copy, fresh: true))
        .getString(Props.downloadUrl);
    return url == null ? null : (copy, url);
  }

  /// Only an address a reader can fetch: https on a real host.
  static String? _public(String url) {
    final u = Uri.tryParse(url);
    if (u == null || u.scheme != 'https' || !u.host.contains('.')) return null;
    return url;
  }
}

/// Runs [Publication.sync] a few seconds after the council changes, one at
/// a time, while a clerk has the app open. A change that comes in during a
/// sync is picked up by a next one.
class PublicationKeeper {
  PublicationKeeper(this.publication,
      {this.delay = const Duration(seconds: 5)}) {
    publication.c.addListener(_changed);
    _changed();
  }
  final Publication publication;
  final Duration delay;
  Timer? _timer;
  bool _running = false;
  bool _again = false;
  bool _disposed = false;

  void _changed() {
    if (_disposed) return;
    _timer?.cancel();
    _timer = Timer(delay, _run);
  }

  Future<void> _run() async {
    if (_disposed) return;
    if (_running) {
      _again = true;
      return;
    }
    _running = true;
    try {
      await publication.sync(server: publication.c.server);
    } catch (e) {
      // The next change tries again.
    } finally {
      _running = false;
    }
    if (_again && !_disposed) {
      _again = false;
      _changed();
    }
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    publication.c.removeListener(_changed);
  }
}

/// Tells openbesluitvorming.nl that [feedUrl] has news, so a new agenda is
/// there within a minute instead of at the next poll. Carries only the
/// address of a feed it already knows; it reads the feed itself.
Future<void> pingOpenBesluitvorming(String feedUrl) async {
  await http
      .post(Uri.parse('https://openbesluitvorming.nl/api/ods/ping'),
          headers: {'content-type': 'application/json'},
          body: jsonEncode({'feedUrl': feedUrl}))
      .timeout(const Duration(seconds: 10));
}
