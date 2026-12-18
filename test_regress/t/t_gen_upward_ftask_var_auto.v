// DESCRIPTION: Verilator: Verilog Test module
//
// Generate conditions reading by upward references automatic variables of functions/tasks,
// illegal (IEEE 1800-2023 13.3.1), which still build with HIERAUTO waived, as earlier versions
// did; the values they take are not checked
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// An automatic variable read by a generate condition, illegal, still builds with HIERAUTO
// waived
module leafa;
  int arm;
  /* verilator lint_off HIERAUTO */
  if ($bits(f.x) == 6) begin : g
    /* verilator lint_on HIERAUTO */
    initial arm = 6;
  end
  else begin : g
    initial arm = 10;
  end
endmodule

// The same read by a generate case and a generate loop
module leafc;
  /* verilator lint_off HIERAUTO */
  case ($bits(
      f.x
  ))
    6: begin : g
    end
    default:
    begin : g
    end
  endcase
  case (1'b1)
    $bits(
        f.x
    ) == 6: begin : gi
    end
    default:
    begin : gi
    end
  endcase
  for (genvar k = 0; k < $bits(f.x); ++k) begin : gl
  end
  /* verilator lint_on HIERAUTO */
endmodule

module pa;
  task automatic f();
    logic [5:0] x;
  endtask
  leafa u ();
  leafc c ();
endmodule

module qa;
  task automatic f();
    logic [9:0] x;
  endtask
  leafa u ();
endmodule

module t;
  pa aa ();
  qa ba ();
endmodule
