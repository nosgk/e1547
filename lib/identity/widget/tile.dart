import 'package:e1547/identity/identity.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/user/user.dart';
import 'package:flutter/material.dart';

class IdentityTile extends StatelessWidget {
  const IdentityTile({
    super.key,
    required this.identity,
    this.trailing,
    this.onTap,
  });

  final Identity identity;
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      key: ValueKey(identity.id),
      title: Text(
        identity.username ?? 'Anonymous'.tr,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(linkToDisplay(identity.host)),
      leading: IdentityAvatar(identity.id),
      trailing: trailing,
      onTap: onTap,
    );
  }
}

class CurrentIdentityTile extends StatelessWidget {
  const CurrentIdentityTile({super.key});

  @override
  Widget build(BuildContext context) {
    final identity = context.watch<IdentityClient>().identity;
    return IntrinsicHeight(
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              borderRadius: const BorderRadius.all(Radius.circular(4)),
              onTap: identity.username != null
                  ? () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (context) =>
                            UserLoadingPage.name(identity.username!),
                      ),
                    )
                  : null,
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Row(
                  children: [
                    IdentityAvatar(identity.id, radius: 32),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            identity.username ?? 'Anonymous'.tr,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(fontWeight: FontWeight.w600),
                          ),
                          Text(
                            linkToDisplay(identity.host),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(color: dimTextColor(context)),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Tooltip(
            message: 'Switch account'.tr,
            child: InkWell(
              borderRadius: const BorderRadius.all(Radius.circular(12)),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (context) => const IdentitiesPage()),
              ),
              child: const Center(
                child: Padding(
                  padding: EdgeInsets.all(12),
                  child: Icon(Icons.swap_horiz),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
