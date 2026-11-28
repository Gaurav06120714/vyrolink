import 'package:flutter/material.dart';
import 'package:vl_host/vl_host.dart';

import '../../app/live.dart';
import '../../app/routes.dart';
import '../../design/tokens.dart';
import '../../app/services.dart';
import '../../design/widgets/avatar.dart';
import '../../design/widgets/states.dart';

/// Doc 16 screen 4: paired contacts with verification badges.
class ContactsScreen extends StatefulWidget {
  const ContactsScreen({super.key});

  @override
  State<ContactsScreen> createState() => _ContactsScreenState();
}

class _ContactsScreenState extends State<ContactsScreen> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        heroTag: null,
        onPressed: () => Routes.pairing(context),
        icon: const Icon(Icons.qr_code_scanner_rounded),
        label: const Text('Add contact'),
      ),
      body: CustomScrollView(
        slivers: [
          const SliverAppBar.large(title: Text('Contacts')),
          Live<List<Contact>>(
            sliver: true,
            load: (api) => api.contacts(),
            builder: (context, contacts) {
              if (contacts.isEmpty) {
                return const SliverFillRemaining(
                  hasScrollBody: false,
                  child: EmptyState(
                    icon: Icons.people_outline_rounded,
                    title: 'No contacts yet',
                    body: 'Contacts are added face to face by scanning each other\'s VYRO LINK code. No phone numbers, no address book.',
                  ),
                );
              }
              final q = _query.trim().toLowerCase();
              final sorted = [...contacts.where((c) => c.displayName.toLowerCase().contains(q))]
                ..sort((a, b) => a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase()));
              final list = SliverList.builder(
                itemCount: sorted.length,
                itemBuilder: (context, i) {
                  final c = sorted[i];
                  return ValueListenableBuilder<Map<String, int>>(
                    valueListenable: context.services.nearby,
                    builder: (context, nearby, _) {
                      final status = [
                        if (nearby.containsKey(idKey(c.contactId))) 'Nearby',
                        c.verified ? 'Verified' : 'Not verified',
                        if (c.blocked) 'Blocked',
                      ].join(' · ');
                      return ListTile(
                        contentPadding: EdgeInsets.symmetric(horizontal: Space.gutter(context), vertical: Space.xs),
                        leading: Avatar(name: c.displayName, seed: c.contactId, size: 44),
                        title: Text(
                          c.displayName,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        subtitle: Text(status),
                        trailing: VerifiedBadge(verified: c.verified, size: 20),
                        onTap: () => Routes.contact(context, c.contactId),
                      );
                    },
                  );
                },
              );
              return SliverMainAxisGroup(
                slivers: [
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(Space.gutter(context), 0, Space.gutter(context), Space.s),
                      child: TextField(
                        decoration: const InputDecoration(
                          prefixIcon: Icon(Icons.search_rounded),
                          hintText: 'Search contacts',
                          isDense: true,
                        ),
                        textInputAction: TextInputAction.search,
                        onChanged: (v) => setState(() => _query = v),
                      ),
                    ),
                  ),
                  if (sorted.isEmpty)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.all(Space.xl),
                        child: Center(child: Text('No contact called "${_query.trim()}"')),
                      ),
                    ),
                  list,
                ],
              );
            },
          ),
          const SliverPadding(padding: EdgeInsets.only(bottom: 96)),
        ],
      ),
    );
  }
}
