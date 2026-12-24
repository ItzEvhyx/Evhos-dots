  const FULL_TURN = 2 * Math.PI;

  function addSurface(mesh, rows, columns, sample) {
    const first = mesh.vertices.length;
    for (let row = 0; row <= rows; row++) {
      for (let column = 0; column <= columns; column++) {
        mesh.vertices.push(sample(row / rows, column / columns));
      }
    }
    for (let row = 0; row < rows; row++) {
      for (let column = 0; column < columns; column++) {
        const a = first + row * (columns + 1) + column;
        const d = a + columns + 1;
        mesh.triangles.push([a, a + 1, d], [a + 1, d + 1, d]);
      }
    }
  }

  function ellipsoid(mesh, [cx, cy, cz], [rx, ry, rz], tone, roll = 0) {
    const sinRoll = Math.sin(roll);
    const cosRoll = Math.cos(roll);
    addSurface(mesh, 15, 24, (v, u) => {
      const angle = u * FULL_TURN;
      const polar = v * Math.PI;
      const x = Math.sin(polar) * Math.cos(angle);
      const y = Math.cos(polar);
      const z = Math.sin(polar) * Math.sin(angle);
      const nx = x / rx;
      const ny = y / ry;
      const nz = z / rz;
      const n = Math.hypot(nx, ny, nz);
      return [
        cx + x * rx * cosRoll - y * ry * sinRoll,
        cy + x * rx * sinRoll + y * ry * cosRoll,
        cz + z * rz,
        (nx * cosRoll - ny * sinRoll) / n, (nx * sinRoll + ny * cosRoll) / n, nz / n, tone,
      ];
    });
  }

  function roundedBox(mesh, center, half, radius, tone, segments = 5) {
    const inner = half.map(size => size - radius);
    for (let face = 0; face < 3; face++) {
      const horizontal = (face + 1) % 3;
      const vertical = (face + 2) % 3;
      for (const side of [-1, 1]) {
        addSurface(mesh, segments, segments, (v, u) => {
          const pos = [0, 0, 0];
          const faceCoordinate = (size, f) => {
            if (f < 1 / segments) return -size + 2 * radius * segments * f;
            if (f > 1 - 1 / segments) return size - 2 * radius * segments * (1 - f);
            return (size - 2 * radius) * (2 * (f * segments - 1) / (segments - 2) - 1);
          };
          pos[face] = side * half[face];
          pos[horizontal] = faceCoordinate(half[horizontal], u);
          pos[vertical] = faceCoordinate(half[vertical], v);
          const core = pos.map((coordinate, index) => Math.max(-inner[index], Math.min(inner[index], coordinate)));
          const normal = pos.map((coordinate, index) => coordinate - core[index]);
          const length = Math.hypot(...normal);
          return [
            ...core.map((coordinate, index) => coordinate + radius * normal[index] / length + center[index]),
            ...normal.map(coordinate => coordinate / length), tone,
          ];
        });
      }
    }
  }

  function headband(mesh, rx, ry, centerY, tube, depth, tone) {
    addSurface(mesh, 34, 14, (v, u) => {
      const arch = Math.PI * v;
      const cross = u * FULL_TURN;
      const x = Math.cos(arch);
      const y = Math.sin(arch);
      const parameter = Math.cos(cross);
      const z = Math.sin(cross);
      return [
        (rx + tube * parameter) * x, centerY + (ry + tube * parameter) * y, depth * z,
        x * parameter, y * parameter, z, tone,
      ];
    });
  }

  function earCushion(mesh, side) {
    addSurface(mesh, 36, 18, (v, u) => {
      const around = v * FULL_TURN;
      const cross = u * FULL_TURN;
      const cy = Math.cos(around), sz = Math.sin(around);
      const width = Math.cos(cross), thickness = Math.sin(cross);
      return [-side * (.219 + thickness * .183), cy * (.459 + width * .132),
        sz * (.393 + width * .132), -side * thickness, cy * width, sz * width, .86];
    });
  }

  function setCupAngle(mesh, firstVertex, side) {
    const yaw = -side * .20;
    const roll = -side * .24;
    const yawSine = Math.sin(yaw), yawCosine = Math.cos(yaw);
    const rollSine = Math.sin(roll), rollCosine = Math.cos(roll);
    const rotate = (x, y, z) => {
      const turnedX = x * yawCosine + z * yawSine;
      const turnedZ = z * yawCosine - x * yawSine;
      return [
        turnedX * rollCosine - y * rollSine,
        turnedX * rollSine + y * rollCosine,
        turnedZ,
      ];
    };
    for (let index = firstVertex; index < mesh.vertices.length; index++) {
      const [x, y, z, nx, ny, nz, material] = mesh.vertices[index];
      const [cupX, cupY, cupZ] = rotate(x, y, z);
      mesh.vertices[index] = [cupX + side * .863, cupY - .63, cupZ + side * .035,
        ...rotate(nx, ny, nz), material];
    }
  }

  function speakerBody(mesh) {
    const profile = [
      [-1.25, .26, .62], [-1.23, .37, .62], [-1.16, .48, .62], [-1.06, .52, .84],
      [-.91, .52, .62], [-.85, .51, .84], [.85, .51, .84], [.91, .52, .62],
      [1.06, .52, .84], [1.16, .48, .62], [1.23, .37, .62], [1.25, .26, .62],
    ];
    for (let index = 0; index < profile.length - 1; index++) {
      const [startX, startRadius, tone] = profile[index];
      const [endX, endRadius] = profile[index + 1];
      const slope = (startRadius - endRadius) / (endX - startX);
      const n = Math.hypot(slope, 1);
      addSurface(mesh, 1, 36, (v, u) => {
        const radius = startRadius + (endRadius - startRadius) * v;
        const y = Math.cos(u * FULL_TURN);
        const z = Math.sin(u * FULL_TURN);
        return [startX + (endX - startX) * v, y * radius, z * radius,
          slope / n, y / n, z / n, tone];
      });
    }
  }

  function wifiArc(mesh, span, radius, centerY) {
    addSurface(mesh, 25, 16, (v, u) => {
      const arch = (v * 2 - 1) * span;
      const cross = u * FULL_TURN;
      const x = Math.sin(arch), y = Math.cos(arch);
      const normal = Math.cos(cross), depth = Math.sin(cross);
      return [x * (radius + .11 * normal), centerY + y * (radius + .11 * normal),
        .16 * depth, x * normal, y * normal, depth, .92];
    });
    for (const side of [-1, 1]) {
      const angle = span * side;
      ellipsoid(mesh, [Math.sin(angle) * radius, centerY + Math.cos(angle) * radius, 0],
        [.11, .11, .16], .92);
    }
  }

  const modelBuilders = {
    wifi(mesh) {
      for (const radius of [1.34, .96, .59]) wifiArc(mesh, .89, radius, -.69);
      ellipsoid(mesh, [0, -.63, 0], [.165, .161, .174], 1.0);
    },
    headphones(mesh) {
      headband(mesh, .99, 1.09, .123, .083, .247, .98);
      headband(mesh, .949, 1.053, .118, .057, .210, .63);
      for (const side of [-1, 1]) {
        const x = side * .979;
        roundedBox(mesh, [x, .058, .012], [.091, .152, .232], .059, .76, 7);
        ellipsoid(mesh, [x - side * .012, -.141, .033], [.087, .253, .163], .85, -side * .22);

        const firstVertex = mesh.vertices.length;
        ellipsoid(mesh, [side * .012, 0, 0], [.269, .642, .560], .82);
        ellipsoid(mesh, [side * .209, 0, 0], [.136, .557, .480], 1.0);
        ellipsoid(mesh, [side * .293, 0, .005], [.080, .488, .424], .74);
        ellipsoid(mesh, [-side * .202, 0, 0], [.063, .403, .337], .24);
        earCushion(mesh, side);
        if (side < 0) {
          ellipsoid(mesh, [-.06, -.205, .501], [.061, .046, .054], .44);
          ellipsoid(mesh, [-.08, -.036, .541], [.042, .075, .036], .65);
        }
        setCupAngle(mesh, firstVertex, side);
      }
    },
    earbuds(mesh) {
      for (const side of [-1, 1]) {
        const x = side * .626;
        const height = -side * .105;
        const depth = side * .178;
        ellipsoid(mesh, [x, .375 + height, depth], [.345, .39, .30], 1.14, side * -.41);
        ellipsoid(mesh, [x - side * .228, .37 + height, depth + .20], [.219, .211, .208], 1.04);
        ellipsoid(mesh, [x - side * .290, .36 + height, depth + .355], [.108, .115, .060], .31, side * -.35);
        ellipsoid(mesh, [x + side * .151, -.173 + height, depth + .018], [.118, .438, .118], 1.08, side * .24);
        ellipsoid(mesh, [x + side * .233, -.553 + height, depth + .020], [.108, .061, .111], .69);
        ellipsoid(mesh, [x + side * .150, .516 + height, depth + .233], [.123, .049, .058], .35, side * -.53);
      }
    },
    speaker(mesh) {
      speakerBody(mesh);
      for (const side of [-1, 1]) {
        ellipsoid(mesh, [1.21 * side, 0, 0], [.12, .399, .399], .80);
        ellipsoid(mesh, [1.29 * side, 0, 0], [.074, .29, .29], 1.0);
      }
      roundedBox(mesh, [0, .005, .497], [.245, .153, .027], .024, 1.24);
      for (const x of [-.34, 0, .34]) {
        roundedBox(mesh, [x, .513, -.03], [.08, .025, .055], .022, 1.16, 4);
      }
    },
    phone(mesh) {
      roundedBox(mesh, [0, 0, 0], [.62, 1.13, .122], .11, .83, 8);
      roundedBox(mesh, [0, 0, .108], [.568, 1.07, .026], .023, .52, 7);
      roundedBox(mesh, [0, 0, -.113], [.586, 1.078, .026], .023, .95, 7);
      roundedBox(mesh, [0, .70, -.142], [.602, .15, .061], .051, 1.07, 6);
      for (const x of [-.37, -.14, .39]) {
        const size = x > .2 ? .040 : .084;
        ellipsoid(mesh, [x, .70, -.190], [size, size, .032], .56);
      }
      ellipsoid(mesh, [0, .95, .128], [.035, .037, .018], .44);
    },
    keyboard(mesh) {
      roundedBox(mesh, [0, 0, 0], [1.41, .58, .13], .11, .66, 7);
      roundedBox(mesh, [0, 0, .09], [1.36, .54, .061], .055, .69, 6);
      for (let row = 0; row < 5; row++) {
        const keyCount = row === 4 ? 11 : 13;
        let keyLeft = -1.28;
        for (let column = 0; column < keyCount; column++) {
          const width = row === 4 && column === 4 ? .59 : .194;
          const tone = column === 0 || column > 10 || row === 0 ? .76 : 1.04;
          roundedBox(mesh, [keyLeft + width / 2, .42 - row * .213, .177],
            [width / 2 - .015, .083, .038], .029, tone, 3);
          keyLeft += width;
        }
      }
    },
  };

  function modelStartAngle(model) {
    return model === 'headphones' ? -.88 : model === 'wifi' ? -.27 : -.56;
  }

  function makeDeviceMesh(model) {
    const mesh = { vertices: [], triangles: [] };
    modelBuilders[model](mesh);
    const extent = mesh.vertices.reduce((radius, [x, y, z]) =>
      Math.max(radius, Math.hypot(x, z), Math.abs(y)), 0);
    const tilt = model === 'keyboard' ? .34 : model === 'headphones' ? .17 : .13;
    return { ...mesh, extent, tilt, projection: new Float32Array(mesh.vertices.length * 4) };
  }

  class AsciiTurntable {
    constructor(canvas) {
      this.canvas = canvas;
      this.ctx = canvas.getContext('2d');
      this.models = new Map();
    }

    show(model) {
      if (!this.models.has(model)) this.models.set(model, makeDeviceMesh(model));
      this.mesh = this.models.get(model);
    }

    resize() {
      const { width, height } = this.canvas.getBoundingClientRect();
      if (!width || !height) return;
      const ratio = Math.min(window.devicePixelRatio || 1, 2);
      this.width = width;
      this.height = height;
      this.canvas.width = Math.round(width * ratio);
      this.canvas.height = Math.round(height * ratio);
      this.ctx.setTransform(ratio, 0, 0, ratio, 0, 0);
      this.cellWidth = Math.max(4.6, Math.min(width / 65, height / 39));
      this.cellHeight = this.cellWidth * 1.39;
      this.columns = Math.floor(width / this.cellWidth);
      this.rows = Math.floor(height / this.cellHeight);
      this.depth = new Float32Array(this.columns * this.rows);
      this.shade = new Float32Array(this.depth.length);
      this.ctx.font = (this.cellWidth * 1.56) + 'px monospace';
      this.ctx.textAlign = 'center';
      this.ctx.textBaseline = 'middle';
      this.ctx.fillStyle = getComputedStyle(this.canvas).color;
    }

    render(yaw) {
      const mesh = this.mesh;
      if (!mesh || !this.depth) return;
      yaw %= FULL_TURN;
      const { projection, vertices, triangles, extent, tilt } = mesh;
      const c = Math.cos(yaw);
      const s = Math.sin(yaw);
      const cp = Math.cos(tilt);
      const sp = Math.sin(tilt);
      const scale = Math.min(this.width * .405, this.height * .392) / extent;

      for (const [index, vertex] of vertices.entries()) {
        const [x, y, z, nx, ny, nz, tone] = vertex;
        const viewX = x * c + z * s;
        const zs = z * c - x * s;
        const viewY = y * cp - zs * sp;
        const viewZ = y * sp + zs * cp;
        const perspective = scale * 5.4 / (5.4 - viewZ);
        const lightX = nx * c + nz * s;
        const normalZ = nz * c - nx * s;
        const lightY = ny * cp - normalZ * sp;
        const lightZ = ny * sp + normalZ * cp;
        const diffuse = Math.max(0, -.51 * lightX + .68 * lightY + .52 * lightZ);
        const rim = .11 * (1 - Math.abs(lightZ));
        const offset = index * 4;
        projection[offset] = (this.columns - 1) / 2 + viewX * perspective / this.cellWidth;
        projection[offset + 1] = (this.rows - 1) / 2 - viewY * perspective / this.cellHeight;
        projection[offset + 2] = viewZ;
        projection[offset + 3] = Math.min(1, tone * (.24 + .72 * diffuse + rim));
      }

      this.ctx.clearRect(0, 0, this.width, this.height);
      this.depth.fill(-Infinity);
      for (const [a, b, c] of triangles) this.rasterTriangle(projection, a * 4, b * 4, c * 4);

      const ramp = '.:+*#%@';
      const padX = (this.width - (this.columns - 1) * this.cellWidth) / 2;
      const padY = (this.height - (this.rows - 1) * this.cellHeight) / 2;
      for (let row = 0; row < this.rows; row++) {
        for (let col = 0; col < this.columns; col++) {
          const index = row * this.columns + col;
          if (this.depth[index] === -Infinity) continue;
          const light = this.shade[index];
          const character = ramp[Math.min(ramp.length - 1, Math.floor(light * ramp.length))];
          this.ctx.globalAlpha = .30 + .70 * light;
          this.ctx.fillText(character, padX + col * this.cellWidth, padY + row * this.cellHeight);
        }
      }
    }

    rasterTriangle(vertices, a, b, c) {
      const ax = vertices[a], ay = vertices[a + 1];
      const bx = vertices[b], by = vertices[b + 1];
      const cx = vertices[c], cy = vertices[c + 1];
      const area = (by - cy) * (ax - cx) + (cx - bx) * (ay - cy);
      if (Math.abs(area) < .0001) return;
      const xMin = Math.max(0, Math.ceil(Math.min(ax, bx, cx)));
      const xMax = Math.min(this.columns - 1, Math.floor(Math.max(ax, bx, cx)));
      const yMin = Math.max(0, Math.ceil(Math.min(ay, by, cy)));
      const yMax = Math.min(this.rows - 1, Math.floor(Math.max(ay, by, cy)));
      for (let y = yMin; y <= yMax; y++) {
        for (let x = xMin; x <= xMax; x++) {
          const u = ((by - cy) * (x - cx) + (cx - bx) * (y - cy)) / area;
          const v = ((cy - ay) * (x - cx) + (ax - cx) * (y - cy)) / area;
          const w = 1 - u - v;
          if (Math.min(u, v, w) < -.00001) continue;
          const index = y * this.columns + x;
          const depth = u * vertices[a + 2] + v * vertices[b + 2] + w * vertices[c + 2];
          if (depth <= this.depth[index]) continue;
          this.depth[index] = depth;
          this.shade[index] = u * vertices[a + 3] + v * vertices[b + 3] + w * vertices[c + 3];
        }
      }
    }
  }
