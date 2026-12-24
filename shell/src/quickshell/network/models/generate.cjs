const fs = require('node:fs');
const vm = require('node:vm');
const path = require('node:path');
const source = fs.readFileSync(path.join(__dirname, 'mesh.js'), 'utf8');
const script = `
modelBuilders.mouse = mesh => {
  ellipsoid(mesh, [0, 0, 0], [.57, .98, .31], .83);
  ellipsoid(mesh, [0, .28, .305], [.065, .148, .041], .46);
};
modelBuilders.bluetooth = mesh => {
  roundedBox(mesh, [0, 0, 0], [.68, .86, .20], .18, .69, 8);
  for (const [x, y] of [[0,-.53], [0,-.36], [0,-.18], [0,0], [0,.18], [0,.36], [0,.53], [.14,.39], [.27,.26], [.14,.13], [.14,-.13], [.27,-.26], [.14,-.39], [-.14,.11], [-.27,.22], [-.14,-.11], [-.27,-.22]]) {
    ellipsoid(mesh,[x,y,.191],[.080,.080,.045],1.23);
  }
};
const art = {};
for (const kind of Object.keys(modelBuilders)) {
  const api = new AsciiTurntable({
    getContext: () => ({setTransform(){}, clearRect(){}, fillText(){}}),
    getBoundingClientRect: () => ({width: 420, height: 395}),
  });
  api.resize();
  api.show(kind);
  const frames = [];
  let minX = api.columns, minY = api.rows, maxX = 0, maxY = 0;
  const ramp = '.:+*#%@';
  const frameCount = 88;
  for (let index = 0; index < frameCount; index++) {
    api.render(modelStartAngle(kind) + FULL_TURN * index / frameCount);
    const grid = Array.from({ length: api.rows }, () => Array(api.columns).fill(' '));
    for (let row = 0; row < api.rows; row++) {
      for (let col = 0; col < api.columns; col++) {
        const cell = row * api.columns + col;
        if (api.depth[cell] === -Infinity) continue;
        grid[row][col] = ramp[Math.min(ramp.length - 1, Math.floor(api.shade[cell] * ramp.length))];
        minX = Math.min(minX, col);
        maxX = Math.max(maxX, col);
        minY = Math.min(minY, row);
        maxY = Math.max(maxY, row);
      }
    }
    frames.push(grid);
  }
  art[kind] = {
    columns: maxX - minX + 1,
    rows: maxY - minY + 1,
    frames: frames.map(grid => grid.slice(minY, maxY + 1)
      .map(row => row.slice(minX, maxX + 1).join('')).join('\\n')),
  };
}
return art;
`;
const art = vm.runInNewContext('(function(){' + source + script + '})()', {
  window: { devicePixelRatio: 1 }, getComputedStyle: () => ({ color: '#fff' }),
});
for (const model of Object.values(art)) {
  model.frames = model.frames.map(frame => frame.replace(/([ .:+*#%@])\1{3,}/g,
    (run, character) => '~' + String.fromCharCode(33 + run.length) + character));
}
fs.writeFileSync(path.join(__dirname, '..', 'BluetoothFrames.js'),
  '.pragma library\n// Generated character frames for one 360-degree turn.\n'
  + 'function decode(frame) { return frame.replace(/~(.)(.)/g, function(run, length, character) { '
  + 'return character.repeat(length.charCodeAt(0) - 33); }); }\n'
  + 'var models = ' + JSON.stringify(art) + '\n');
