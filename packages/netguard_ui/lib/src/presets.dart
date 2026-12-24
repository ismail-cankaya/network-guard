import 'model.dart';

/// Hazır siteler; [GuardSite.withSites] sitenin kendi içerik sunucularıdır. Başka hizmetlerle
/// ortak sunucular (ör. googleapis.com) yazılmaz, yoksa onlar da bozulur.
const guardPresets = [
  GuardSite(
    'youtube.com',
    name: 'YouTube',
    withSites: [
      'youtu.be',
      'ytimg.com',
      'googlevideo.com',
      'youtube-nocookie.com',
      'youtubekids.com',
      'youtubei.googleapis.com',
    ],
  ),
  GuardSite(
    'tiktok.com',
    name: 'TikTok',
    withSites: ['tiktokv.com', 'tiktokcdn.com', 'tiktokcdn-us.com', 'tiktokcdn-eu.com', 'ttwstatic.com', 'musical.ly'],
  ),
  GuardSite('instagram.com', name: 'Instagram', withSites: ['cdninstagram.com', 'threads.net', 'threads.com', 'ig.me']),
  GuardSite(
    'facebook.com',
    name: 'Facebook',
    withSites: ['fb.com', 'fbcdn.net', 'messenger.com', 'fb.watch', 'facebook.net'],
  ),
  GuardSite('x.com', name: 'X (Twitter)', withSites: ['twitter.com', 'twimg.com', 't.co']),
  GuardSite('snapchat.com', name: 'Snapchat', withSites: ['snap.com', 'sc-cdn.net', 'snapkit.co']),
  GuardSite(
    'discord.com',
    name: 'Discord',
    withSites: ['discord.gg', 'discordapp.com', 'discordapp.net', 'discord.media'],
  ),
  GuardSite('whatsapp.com', name: 'WhatsApp', withSites: ['whatsapp.net', 'wa.me']),
  GuardSite('reddit.com', name: 'Reddit', withSites: ['redd.it', 'redditmedia.com', 'redditstatic.com']),
  GuardSite('twitch.tv', name: 'Twitch', withSites: ['ttvnw.net', 'jtvnw.net', 'twitchcdn.net']),
  GuardSite('netflix.com', name: 'Netflix', withSites: ['nflxvideo.net', 'nflximg.net', 'nflxext.com', 'nflxso.net']),
  GuardSite('roblox.com', name: 'Roblox', withSites: ['rbxcdn.com']),
  GuardSite('kick.com', name: 'Kick'),
  GuardSite('pinterest.com', name: 'Pinterest', withSites: ['pinimg.com', 'pin.it']),
];
