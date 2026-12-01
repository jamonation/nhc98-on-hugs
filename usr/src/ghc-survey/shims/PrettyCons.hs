-- Workaround for an nhc98 bug: when a module has both `import qualified M` and a
-- selective `import M (T(..))`, the constructors of T are lost. Importing them
-- through this re-export module avoids the clash.
module PrettyCons (Mode(..), TextDetails(..)) where
import Pretty
