/// A Scripture verse shown on Home.
typedef DailyVerse = ({String text, String reference});

/// The verse for [date]. Everyone sees the same one, and it changes daily.
DailyVerse verseFor(DateTime date) {
  final day = DateTime.utc(date.year, date.month, date.day);
  final dayNumber = day.difference(DateTime.utc(2000)).inDays;

  return dailyVerses[dayNumber % dailyVerses.length];
}

/// Apart from the app's original 1 Corinthians 16:13, the wording is from the
/// World English Bible, Catholic Edition, which is in the public domain.
const List<DailyVerse> dailyVerses = [
  (
    text: 'Be watchful, stand firm in the faith, act like men, be strong.',
    reference: '1 Corinthians 16:13',
  ),
  (
    text:
        'Wait for the LORD. Be strong, and let your heart take courage. '
        'Yes, wait for the LORD.',
    reference: 'Psalm 27:14',
  ),
  (
    text:
        'I am the vine. You are the branches. He who remains in me and I in '
        'him bears much fruit, for apart from me you can do nothing.',
    reference: 'John 15:5',
  ),
  (
    text:
        'Let’s not be weary in doing good, for we will reap in due season '
        'if we don’t give up.',
    reference: 'Galatians 6:9',
  ),
  (
    text:
        'Even so, let your light shine before men, that they may see your '
        'good works and glorify your Father who is in heaven.',
    reference: 'Matthew 5:16',
  ),
  (
    text: 'Iron sharpens iron; so a man sharpens his friend’s countenance.',
    reference: 'Proverbs 27:17',
  ),
  (
    text: 'Don’t be overcome by evil, but overcome evil with good.',
    reference: 'Romans 12:21',
  ),
  (
    text: 'I can do all things through Christ who strengthens me.',
    reference: 'Philippians 4:13',
  ),
  (
    text:
        'Come to me, all you who labor and are heavily burdened, and I will '
        'give you rest.',
    reference: 'Matthew 11:28',
  ),
  (
    text:
        'Put on the whole armor of God, that you may be able to stand '
        'against the wiles of the devil.',
    reference: 'Ephesians 6:11',
  ),
  (
    text:
        'My son, if you come to serve the Lord, prepare your soul for '
        'temptation.',
    reference: 'Sirach 2:1',
  ),
  (
    text:
        'Whether therefore you eat or drink, or whatever you do, do all to '
        'the glory of God.',
    reference: '1 Corinthians 10:31',
  ),
  (
    text:
        'Greater love has no one than this, that someone lay down his life '
        'for his friends.',
    reference: 'John 15:13',
  ),
  (
    text:
        'He has shown you, O man, what is good. What does the LORD require '
        'of you, but to act justly, to love mercy, and to walk humbly with '
        'your God?',
    reference: 'Micah 6:8',
  ),
  (
    text:
        'For God didn’t give us a spirit of fear, but of power, love, and '
        'self-control.',
    reference: '2 Timothy 1:7',
  ),
  (
    text:
        'But seek first God’s Kingdom and his righteousness; and all these '
        'things will be given to you as well.',
    reference: 'Matthew 6:33',
  ),
  (
    text: 'Bear one another’s burdens, and so fulfill the law of Christ.',
    reference: 'Galatians 6:2',
  ),
  (
    text: 'Your word is a lamp to my feet, and a light for my path.',
    reference: 'Psalm 119:105',
  ),
  (
    text:
        'Blessed is a person who endures temptation, for when he has been '
        'approved, he will receive the crown of life which the Lord '
        'promised to those who love him.',
    reference: 'James 1:12',
  ),
  (
    text:
        'In nothing be anxious, but in everything, by prayer and petition '
        'with thanksgiving, let your requests be made known to God.',
    reference: 'Philippians 4:6',
  ),
  (
    text:
        'But the souls of the righteous are in the hand of God, and no '
        'torment will touch them.',
    reference: 'Wisdom 3:1',
  ),
  (
    text: 'Finally, be strong in the Lord and in the strength of his might.',
    reference: 'Ephesians 6:10',
  ),
  (
    text:
        'A new commandment I give to you, that you love one another. Just '
        'as I have loved you, you also love one another.',
    reference: 'John 13:34',
  ),
  (
    text:
        'Ask, and it will be given you. Seek, and you will find. Knock, and '
        'it will be opened for you.',
    reference: 'Matthew 7:7',
  ),
  (
    text: 'Let all that you do be done in love.',
    reference: '1 Corinthians 16:14',
  ),
  (
    text:
        'We know that all things work together for good for those who love '
        'God, for those who are called according to his purpose.',
    reference: 'Romans 8:28',
  ),
  (
    text:
        'A faithful friend is a strong defense. He who has found him has '
        'found a treasure.',
    reference: 'Sirach 6:14',
  ),
  (
    text:
        'I have fought the good fight. I have finished the course. I have '
        'kept the faith.',
    reference: '2 Timothy 4:7',
  ),
  (
    text:
        'Be subject therefore to God. Resist the devil, and he will flee '
        'from you.',
    reference: 'James 4:7',
  ),
  (
    text:
        'Whatever you do, in word or in deed, do all in the name of the '
        'Lord Jesus, giving thanks to God the Father through him.',
    reference: 'Colossians 3:17',
  ),
  (
    text: 'Blessed are the pure in heart, for they shall see God.',
    reference: 'Matthew 5:8',
  ),
];
