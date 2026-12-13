/**
 * @name 示例音源（内置）
 * @description 演示洛雪脚本协议：搜索与取流都经自有解析服务
 * @version 1.0.0
 */

const API = 'https://blm.wisp.uno';

function req(url, cb) {
  lx.request(url, { method: 'GET' }, function (err, resp) {
    if (err) return cb(err);
    try {
      cb(null, typeof resp.body === 'string' ? JSON.parse(resp.body) : resp.body);
    } catch (e) {
      cb(e);
    }
  });
}

lx.on('request', function ({ source, action, info }) {
  if (action === 'search') {
    const kw = encodeURIComponent(info.keyword || '');
    req(`${API}/api/bili/search?keyword=${kw}`, function (err, data) {
      if (err) return lx.send('response', { error: String(err) });
      const list = (data && data.data) || [];
      lx.send('response', {
        data: list.map((it) => ({
          songmid: it.bvid,
          name: it.title,
          singer: it.author,
          albumName: '',
        })),
      });
    });
    return;
  }
  if (action === 'musicUrl') {
    const bvid = (info.musicInfo && (info.musicInfo.songmid || info.musicInfo.bvid)) || '';
    req(`${API}/api/bili/play?bvid=${bvid}`, function (err, data) {
      if (err) return lx.send('response', { error: String(err) });
      const dash = data && data.data && data.data.dash;
      const url = dash && dash.bestAudio && dash.bestAudio.url;
      if (!url) return lx.send('response', { error: 'no audio' });
      lx.send('response', { url: `${API}/api/bili/proxy?url=${encodeURIComponent(url)}` });
    });
  }
});

lx.send('inited', {
  status: true,
  sources: {
    bilibili: {
      name: '示例源',
      type: 'music',
      actions: ['search', 'musicUrl'],
      qualitys: ['192k'],
    },
  },
});
