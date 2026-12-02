// lotus – the Lotus plugin with the web panel's part: LotusBridge, and the overworld's generator for world events
// when bukkit.yml asks for it (worlds: world: generator: LotusBridge:events – see EventGenerator.java). It is the
// plugin's main class when the whole plugin was built (lib/mc/run.zsh writes it into plugin.yml); a server too old
// for that gets LotusBridge alone.
package lotus.bridge;

import org.bukkit.generator.ChunkGenerator;

public final class LotusPlugin extends LotusBridge {
  @Override
  public ChunkGenerator getDefaultWorldGenerator(String world, String id) {
    return new EventGenerator(world);
  }
}
