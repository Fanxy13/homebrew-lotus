// lotus – reads a Litematica schematic (.litematic): gzip-compressed NBT with one or more regions, each a palette of
// block states and the blocks as indices into it, packed into longs (an index may span two longs). Only the blocks
// are read – containers stay empty, signs blank, entities are left out.
package lotus.bridge;

import java.io.DataInputStream;
import java.io.IOException;
import java.io.InputStream;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.zip.GZIPInputStream;

final class Litematic {
  // one block of the schematic: where (from the schematic's smallest corner) and what ("minecraft:stone[...]")
  static final class Block {
    final int x, y, z;
    final String state;

    Block(int x, int y, int z, String state) {
      this.x = x;
      this.y = y;
      this.z = z;
      this.state = state;
    }
  }

  final List<Block> blocks = new ArrayList<>();
  int sizeX, sizeY, sizeZ;
  String name = "";

  static Litematic read(Path file) throws IOException {
    try (InputStream in = new GZIPInputStream(Files.newInputStream(file));
         DataInputStream d = new DataInputStream(in)) {
      if (d.readByte() != 10) throw new IOException("not an NBT file");
      d.readUTF();
      @SuppressWarnings("unchecked")
      Map<String, Object> root = (Map<String, Object>) tag(d, 10, 0);
      return from(root);
    }
  }

  @SuppressWarnings("unchecked")
  private static Litematic from(Map<String, Object> root) throws IOException {
    Litematic l = new Litematic();
    Object meta = root.get("Metadata");
    if (meta instanceof Map && ((Map<String, Object>) meta).get("Name") instanceof String) l.name = (String) ((Map<String, Object>) meta).get("Name");
    Object regions = root.get("Regions");
    if (!(regions instanceof Map)) throw new IOException("no regions – not a .litematic");
    int minX = Integer.MAX_VALUE, minY = Integer.MAX_VALUE, minZ = Integer.MAX_VALUE, maxX = Integer.MIN_VALUE, maxY = Integer.MIN_VALUE, maxZ = Integer.MIN_VALUE;
    List<Block> raw = new ArrayList<>();
    for (Object o : ((Map<String, Object>) regions).values()) {
      Map<String, Object> r = (Map<String, Object>) o;
      int[] pos = vec(r.get("Position")), size = vec(r.get("Size"));
      int sx = Math.abs(size[0]), sy = Math.abs(size[1]), sz = Math.abs(size[2]);
      if ((long) sx * sy * sz > 4_000_000L) throw new IOException("a region is too big (more than 4 million blocks)");
      // a negative size counts back from the position
      int ox = pos[0] + (size[0] < 0 ? size[0] + 1 : 0), oy = pos[1] + (size[1] < 0 ? size[1] + 1 : 0), oz = pos[2] + (size[2] < 0 ? size[2] + 1 : 0);
      List<Object> paletteTags = (List<Object>) r.get("BlockStatePalette");
      long[] bits = (long[]) r.get("BlockStates");
      if (paletteTags == null || bits == null) continue;
      String[] palette = new String[paletteTags.size()];
      for (int i = 0; i < palette.length; i++) palette[i] = state((Map<String, Object>) paletteTags.get(i));
      int per = Math.max(2, 32 - Integer.numberOfLeadingZeros(Math.max(1, palette.length - 1)));
      long mask = (1L << per) - 1;
      long volume = (long) sx * sy * sz;
      for (long i = 0; i < volume; i++) {
        long start = i * per;
        int a = (int) (start >> 6), b = (int) (((i + 1) * per - 1) >> 6), off = (int) (start & 63);
        if (b >= bits.length) break;
        long v = a == b ? (bits[a] >>> off) & mask : ((bits[a] >>> off) | (bits[b] << (64 - off))) & mask;
        if (v >= palette.length) continue;
        String st = palette[(int) v];
        if (st.equals("minecraft:air") || st.equals("minecraft:cave_air") || st.equals("minecraft:void_air")) continue;
        int x = (int) (i % sx), z = (int) ((i / sx) % sz), y = (int) (i / ((long) sx * sz));
        int wx = ox + x, wy = oy + y, wz = oz + z;
        raw.add(new Block(wx, wy, wz, st));
        minX = Math.min(minX, wx); minY = Math.min(minY, wy); minZ = Math.min(minZ, wz);
        maxX = Math.max(maxX, wx); maxY = Math.max(maxY, wy); maxZ = Math.max(maxZ, wz);
      }
    }
    if (raw.isEmpty()) throw new IOException("the schematic has no blocks");
    for (Block b : raw) l.blocks.add(new Block(b.x - minX, b.y - minY, b.z - minZ, b.state));
    l.sizeX = maxX - minX + 1;
    l.sizeY = maxY - minY + 1;
    l.sizeZ = maxZ - minZ + 1;
    return l;
  }

  @SuppressWarnings("unchecked")
  private static int[] vec(Object o) throws IOException {
    if (!(o instanceof Map)) throw new IOException("a region without its size");
    Map<String, Object> m = (Map<String, Object>) o;
    return new int[] {num(m.get("x")), num(m.get("y")), num(m.get("z"))};
  }

  private static int num(Object o) {
    return o instanceof Number ? ((Number) o).intValue() : 0;
  }

  @SuppressWarnings("unchecked")
  private static String state(Map<String, Object> t) {
    String name = String.valueOf(t.get("Name"));
    Object props = t.get("Properties");
    if (!(props instanceof Map) || ((Map<String, Object>) props).isEmpty()) return name;
    StringBuilder sb = new StringBuilder(name).append('[');
    boolean first = true;
    for (Map.Entry<String, Object> e : ((Map<String, Object>) props).entrySet()) {
      if (!first) sb.append(',');
      sb.append(e.getKey()).append('=').append(e.getValue());
      first = false;
    }
    return sb.append(']').toString();
  }

  // ── NBT ──
  private static Object tag(DataInputStream d, int type, int depth) throws IOException {
    if (depth > 64) throw new IOException("too deep");
    switch (type) {
      case 1: return d.readByte();
      case 2: return d.readShort();
      case 3: return d.readInt();
      case 4: return d.readLong();
      case 5: return d.readFloat();
      case 6: return d.readDouble();
      case 7: {
        byte[] b = new byte[len(d)];
        d.readFully(b);
        return b;
      }
      case 8: return d.readUTF();
      case 9: {
        int t = d.readByte(), n = len(d);
        List<Object> l = new ArrayList<>(Math.min(n, 4096));
        for (int i = 0; i < n; i++) l.add(tag(d, t, depth + 1));
        return l;
      }
      case 10: {
        Map<String, Object> m = new HashMap<>();
        while (true) {
          int t = d.readByte();
          if (t == 0) return m;
          String k = d.readUTF();
          m.put(k, tag(d, t, depth + 1));
        }
      }
      case 11: {
        int[] a = new int[len(d)];
        for (int i = 0; i < a.length; i++) a[i] = d.readInt();
        return a;
      }
      case 12: {
        long[] a = new long[len(d)];
        for (int i = 0; i < a.length; i++) a[i] = d.readLong();
        return a;
      }
      default:
        throw new IOException("unknown NBT tag " + type);
    }
  }

  private static int len(DataInputStream d) throws IOException {
    int n = d.readInt();
    if (n < 0 || n > 64_000_000) throw new IOException("a bad length in the file");
    return n;
  }
}
