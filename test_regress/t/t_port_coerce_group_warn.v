// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Drivers of coerced input ports, connected through declared inout or input ports, directly or
// three levels down, to nets that a force, a pull, a driver of a strength or another instance's
// weak driver of a bit also drives, or to buses another of whose bits these drive, and output
// port connections writing input ports, of which ASSIGNIN is told, as the coerced values may be
// resolved wrong

// xpaths/inout_force_1.sv
module x_inout_force_1_leaf (
    input wire x,
    input wire d,
    output wire s
);
  assign x = d;
  assign s = x;
endmodule
module x_inout_force_1_mid0 (
    inout wire x,
    input wire d,
    output wire s
);
  x_inout_force_1_leaf i (
      x,
      d,
      s
  );
endmodule
module x_inout_force_1_top;
  bit d = 0, b = 1;
  wire p;
  wire s;
  x_inout_force_1_mid0 m (
      p,
      d,
      s
  );
  initial begin
    #1;
    force p = 1'b1;
    #2;
    release p;
  end
endmodule

// xpaths/inout_force_3.sv
module x_inout_force_3_leaf (
    input wire x,
    input wire d,
    output wire s
);
  assign x = d;
  assign s = x;
endmodule
module x_inout_force_3_mid0 (
    inout wire x,
    input wire d,
    output wire s
);
  x_inout_force_3_leaf i (
      x,
      d,
      s
  );
endmodule
module x_inout_force_3_mid1 (
    inout wire x,
    input wire d,
    output wire s
);
  x_inout_force_3_mid0 i (
      x,
      d,
      s
  );
endmodule
module x_inout_force_3_mid2 (
    inout wire x,
    input wire d,
    output wire s
);
  x_inout_force_3_mid1 i (
      x,
      d,
      s
  );
endmodule
module x_inout_force_3_top;
  bit d = 0, b = 1;
  wire p;
  wire s;
  x_inout_force_3_mid2 m (
      p,
      d,
      s
  );
  initial begin
    #1;
    force p = 1'b1;
    #2;
    release p;
  end
endmodule

// xpaths/inout_pull_1.sv
module x_inout_pull_1_leaf (
    input wire x,
    input wire d,
    output wire s
);
  assign x = d;
  assign s = x;
endmodule
module x_inout_pull_1_mid0 (
    inout wire x,
    input wire d,
    output wire s
);
  x_inout_pull_1_leaf i (
      x,
      d,
      s
  );
endmodule
module x_inout_pull_1_top;
  bit d = 0, b = 1;
  wire p;
  wire s;
  x_inout_pull_1_mid0 m (
      p,
      d,
      s
  );
  pullup (p);
endmodule

// xpaths/inout_pull_3.sv
module x_inout_pull_3_leaf (
    input wire x,
    input wire d,
    output wire s
);
  assign x = d;
  assign s = x;
endmodule
module x_inout_pull_3_mid0 (
    inout wire x,
    input wire d,
    output wire s
);
  x_inout_pull_3_leaf i (
      x,
      d,
      s
  );
endmodule
module x_inout_pull_3_mid1 (
    inout wire x,
    input wire d,
    output wire s
);
  x_inout_pull_3_mid0 i (
      x,
      d,
      s
  );
endmodule
module x_inout_pull_3_mid2 (
    inout wire x,
    input wire d,
    output wire s
);
  x_inout_pull_3_mid1 i (
      x,
      d,
      s
  );
endmodule
module x_inout_pull_3_top;
  bit d = 0, b = 1;
  wire p;
  wire s;
  x_inout_pull_3_mid2 m (
      p,
      d,
      s
  );
  pullup (p);
endmodule

// xpaths/inout_select_1.sv
module x_inout_select_1_leaf (
    input wire x,
    input wire d,
    output wire s
);
  assign x = d;
  assign s = x;
endmodule
module x_inout_select_1_sibling (
    output wire q,
    input wire d
);
  assign (weak0, weak1) q = d;
endmodule
module x_inout_select_1_mid0 (
    inout wire x,
    input wire d,
    output wire s
);
  x_inout_select_1_leaf i (
      x,
      d,
      s
  );
endmodule
module x_inout_select_1_top;
  bit d = 0, b = 1;
  wire [1:0] p;
  wire s;
  x_inout_select_1_mid0 m (
      p[0],
      d,
      s
  );
  x_inout_select_1_sibling j (
      p[0],
      b
  );
endmodule

// xpaths/inout_select_3.sv
module x_inout_select_3_leaf (
    input wire x,
    input wire d,
    output wire s
);
  assign x = d;
  assign s = x;
endmodule
module x_inout_select_3_sibling (
    output wire q,
    input wire d
);
  assign (weak0, weak1) q = d;
endmodule
module x_inout_select_3_mid0 (
    inout wire x,
    input wire d,
    output wire s
);
  x_inout_select_3_leaf i (
      x,
      d,
      s
  );
endmodule
module x_inout_select_3_mid1 (
    inout wire x,
    input wire d,
    output wire s
);
  x_inout_select_3_mid0 i (
      x,
      d,
      s
  );
endmodule
module x_inout_select_3_mid2 (
    inout wire x,
    input wire d,
    output wire s
);
  x_inout_select_3_mid1 i (
      x,
      d,
      s
  );
endmodule
module x_inout_select_3_top;
  bit d = 0, b = 1;
  wire [1:0] p;
  wire s;
  x_inout_select_3_mid2 m (
      p[0],
      d,
      s
  );
  x_inout_select_3_sibling j (
      p[0],
      b
  );
endmodule

// xpaths/inout_supply_1.sv
module x_inout_supply_1_leaf (
    input wire x,
    input wire d,
    output wire s
);
  assign x = d;
  assign s = x;
endmodule
module x_inout_supply_1_sibling (
    output wire q,
    input wire d
);
  assign (supply0, supply1) q = d;
endmodule
module x_inout_supply_1_mid0 (
    inout wire x,
    input wire d,
    output wire s
);
  x_inout_supply_1_leaf i (
      x,
      d,
      s
  );
endmodule
module x_inout_supply_1_top;
  bit d = 0, b = 1;
  wire p;
  wire s;
  x_inout_supply_1_mid0 m (
      p,
      d,
      s
  );
  x_inout_supply_1_sibling j (
      p,
      b
  );
endmodule

// xpaths/inout_supply_3.sv
module x_inout_supply_3_leaf (
    input wire x,
    input wire d,
    output wire s
);
  assign x = d;
  assign s = x;
endmodule
module x_inout_supply_3_sibling (
    output wire q,
    input wire d
);
  assign (supply0, supply1) q = d;
endmodule
module x_inout_supply_3_mid0 (
    inout wire x,
    input wire d,
    output wire s
);
  x_inout_supply_3_leaf i (
      x,
      d,
      s
  );
endmodule
module x_inout_supply_3_mid1 (
    inout wire x,
    input wire d,
    output wire s
);
  x_inout_supply_3_mid0 i (
      x,
      d,
      s
  );
endmodule
module x_inout_supply_3_mid2 (
    inout wire x,
    input wire d,
    output wire s
);
  x_inout_supply_3_mid1 i (
      x,
      d,
      s
  );
endmodule
module x_inout_supply_3_top;
  bit d = 0, b = 1;
  wire p;
  wire s;
  x_inout_supply_3_mid2 m (
      p,
      d,
      s
  );
  x_inout_supply_3_sibling j (
      p,
      b
  );
endmodule

// xpaths/inout_weak_1.sv
module x_inout_weak_1_leaf (
    input wire x,
    input wire d,
    output wire s
);
  assign x = d;
  assign s = x;
endmodule
module x_inout_weak_1_sibling (
    output wire q,
    input wire d
);
  assign (weak0, weak1) q = d;
endmodule
module x_inout_weak_1_mid0 (
    inout wire x,
    input wire d,
    output wire s
);
  x_inout_weak_1_leaf i (
      x,
      d,
      s
  );
endmodule
module x_inout_weak_1_top;
  bit d = 0, b = 1;
  wire p;
  wire s;
  x_inout_weak_1_mid0 m (
      p,
      d,
      s
  );
  x_inout_weak_1_sibling j (
      p,
      b
  );
endmodule

// xpaths/inout_weak_3.sv
module x_inout_weak_3_leaf (
    input wire x,
    input wire d,
    output wire s
);
  assign x = d;
  assign s = x;
endmodule
module x_inout_weak_3_sibling (
    output wire q,
    input wire d
);
  assign (weak0, weak1) q = d;
endmodule
module x_inout_weak_3_mid0 (
    inout wire x,
    input wire d,
    output wire s
);
  x_inout_weak_3_leaf i (
      x,
      d,
      s
  );
endmodule
module x_inout_weak_3_mid1 (
    inout wire x,
    input wire d,
    output wire s
);
  x_inout_weak_3_mid0 i (
      x,
      d,
      s
  );
endmodule
module x_inout_weak_3_mid2 (
    inout wire x,
    input wire d,
    output wire s
);
  x_inout_weak_3_mid1 i (
      x,
      d,
      s
  );
endmodule
module x_inout_weak_3_top;
  bit d = 0, b = 1;
  wire p;
  wire s;
  x_inout_weak_3_mid2 m (
      p,
      d,
      s
  );
  x_inout_weak_3_sibling j (
      p,
      b
  );
endmodule

// xpaths/input_force_1.sv
module x_input_force_1_leaf (
    input wire x,
    input wire d,
    output wire s
);
  assign x = d;
  assign s = x;
endmodule
module x_input_force_1_mid0 (
    input wire x,
    input wire d,
    output wire s
);
  x_input_force_1_leaf i (
      x,
      d,
      s
  );
endmodule
module x_input_force_1_top;
  bit d = 0, b = 1;
  wire p;
  wire s;
  x_input_force_1_mid0 m (
      p,
      d,
      s
  );
  initial begin
    #1;
    force p = 1'b1;
    #2;
    release p;
  end
endmodule

// xpaths/input_force_3.sv
module x_input_force_3_leaf (
    input wire x,
    input wire d,
    output wire s
);
  assign x = d;
  assign s = x;
endmodule
module x_input_force_3_mid0 (
    input wire x,
    input wire d,
    output wire s
);
  x_input_force_3_leaf i (
      x,
      d,
      s
  );
endmodule
module x_input_force_3_mid1 (
    input wire x,
    input wire d,
    output wire s
);
  x_input_force_3_mid0 i (
      x,
      d,
      s
  );
endmodule
module x_input_force_3_mid2 (
    input wire x,
    input wire d,
    output wire s
);
  x_input_force_3_mid1 i (
      x,
      d,
      s
  );
endmodule
module x_input_force_3_top;
  bit d = 0, b = 1;
  wire p;
  wire s;
  x_input_force_3_mid2 m (
      p,
      d,
      s
  );
  initial begin
    #1;
    force p = 1'b1;
    #2;
    release p;
  end
endmodule

// xpaths/input_pull_1.sv
module x_input_pull_1_leaf (
    input wire x,
    input wire d,
    output wire s
);
  assign x = d;
  assign s = x;
endmodule
module x_input_pull_1_mid0 (
    input wire x,
    input wire d,
    output wire s
);
  x_input_pull_1_leaf i (
      x,
      d,
      s
  );
endmodule
module x_input_pull_1_top;
  bit d = 0, b = 1;
  wire p;
  wire s;
  x_input_pull_1_mid0 m (
      p,
      d,
      s
  );
  pullup (p);
endmodule

// xpaths/input_pull_3.sv
module x_input_pull_3_leaf (
    input wire x,
    input wire d,
    output wire s
);
  assign x = d;
  assign s = x;
endmodule
module x_input_pull_3_mid0 (
    input wire x,
    input wire d,
    output wire s
);
  x_input_pull_3_leaf i (
      x,
      d,
      s
  );
endmodule
module x_input_pull_3_mid1 (
    input wire x,
    input wire d,
    output wire s
);
  x_input_pull_3_mid0 i (
      x,
      d,
      s
  );
endmodule
module x_input_pull_3_mid2 (
    input wire x,
    input wire d,
    output wire s
);
  x_input_pull_3_mid1 i (
      x,
      d,
      s
  );
endmodule
module x_input_pull_3_top;
  bit d = 0, b = 1;
  wire p;
  wire s;
  x_input_pull_3_mid2 m (
      p,
      d,
      s
  );
  pullup (p);
endmodule

// xpaths/input_select_1.sv
module x_input_select_1_leaf (
    input wire x,
    input wire d,
    output wire s
);
  assign x = d;
  assign s = x;
endmodule
module x_input_select_1_sibling (
    output wire q,
    input wire d
);
  assign (weak0, weak1) q = d;
endmodule
module x_input_select_1_mid0 (
    input wire x,
    input wire d,
    output wire s
);
  x_input_select_1_leaf i (
      x,
      d,
      s
  );
endmodule
module x_input_select_1_top;
  bit d = 0, b = 1;
  wire [1:0] p;
  wire s;
  x_input_select_1_mid0 m (
      p[0],
      d,
      s
  );
  x_input_select_1_sibling j (
      p[0],
      b
  );
endmodule

// xpaths/input_select_3.sv
module x_input_select_3_leaf (
    input wire x,
    input wire d,
    output wire s
);
  assign x = d;
  assign s = x;
endmodule
module x_input_select_3_sibling (
    output wire q,
    input wire d
);
  assign (weak0, weak1) q = d;
endmodule
module x_input_select_3_mid0 (
    input wire x,
    input wire d,
    output wire s
);
  x_input_select_3_leaf i (
      x,
      d,
      s
  );
endmodule
module x_input_select_3_mid1 (
    input wire x,
    input wire d,
    output wire s
);
  x_input_select_3_mid0 i (
      x,
      d,
      s
  );
endmodule
module x_input_select_3_mid2 (
    input wire x,
    input wire d,
    output wire s
);
  x_input_select_3_mid1 i (
      x,
      d,
      s
  );
endmodule
module x_input_select_3_top;
  bit d = 0, b = 1;
  wire [1:0] p;
  wire s;
  x_input_select_3_mid2 m (
      p[0],
      d,
      s
  );
  x_input_select_3_sibling j (
      p[0],
      b
  );
endmodule

// xpaths/input_supply_1.sv
module x_input_supply_1_leaf (
    input wire x,
    input wire d,
    output wire s
);
  assign x = d;
  assign s = x;
endmodule
module x_input_supply_1_sibling (
    output wire q,
    input wire d
);
  assign (supply0, supply1) q = d;
endmodule
module x_input_supply_1_mid0 (
    input wire x,
    input wire d,
    output wire s
);
  x_input_supply_1_leaf i (
      x,
      d,
      s
  );
endmodule
module x_input_supply_1_top;
  bit d = 0, b = 1;
  wire p;
  wire s;
  x_input_supply_1_mid0 m (
      p,
      d,
      s
  );
  x_input_supply_1_sibling j (
      p,
      b
  );
endmodule

// xpaths/input_supply_3.sv
module x_input_supply_3_leaf (
    input wire x,
    input wire d,
    output wire s
);
  assign x = d;
  assign s = x;
endmodule
module x_input_supply_3_sibling (
    output wire q,
    input wire d
);
  assign (supply0, supply1) q = d;
endmodule
module x_input_supply_3_mid0 (
    input wire x,
    input wire d,
    output wire s
);
  x_input_supply_3_leaf i (
      x,
      d,
      s
  );
endmodule
module x_input_supply_3_mid1 (
    input wire x,
    input wire d,
    output wire s
);
  x_input_supply_3_mid0 i (
      x,
      d,
      s
  );
endmodule
module x_input_supply_3_mid2 (
    input wire x,
    input wire d,
    output wire s
);
  x_input_supply_3_mid1 i (
      x,
      d,
      s
  );
endmodule
module x_input_supply_3_top;
  bit d = 0, b = 1;
  wire p;
  wire s;
  x_input_supply_3_mid2 m (
      p,
      d,
      s
  );
  x_input_supply_3_sibling j (
      p,
      b
  );
endmodule

// xpaths/input_weak_1.sv
module x_input_weak_1_leaf (
    input wire x,
    input wire d,
    output wire s
);
  assign x = d;
  assign s = x;
endmodule
module x_input_weak_1_sibling (
    output wire q,
    input wire d
);
  assign (weak0, weak1) q = d;
endmodule
module x_input_weak_1_mid0 (
    input wire x,
    input wire d,
    output wire s
);
  x_input_weak_1_leaf i (
      x,
      d,
      s
  );
endmodule
module x_input_weak_1_top;
  bit d = 0, b = 1;
  wire p;
  wire s;
  x_input_weak_1_mid0 m (
      p,
      d,
      s
  );
  x_input_weak_1_sibling j (
      p,
      b
  );
endmodule

// xpaths/input_weak_3.sv
module x_input_weak_3_leaf (
    input wire x,
    input wire d,
    output wire s
);
  assign x = d;
  assign s = x;
endmodule
module x_input_weak_3_sibling (
    output wire q,
    input wire d
);
  assign (weak0, weak1) q = d;
endmodule
module x_input_weak_3_mid0 (
    input wire x,
    input wire d,
    output wire s
);
  x_input_weak_3_leaf i (
      x,
      d,
      s
  );
endmodule
module x_input_weak_3_mid1 (
    input wire x,
    input wire d,
    output wire s
);
  x_input_weak_3_mid0 i (
      x,
      d,
      s
  );
endmodule
module x_input_weak_3_mid2 (
    input wire x,
    input wire d,
    output wire s
);
  x_input_weak_3_mid1 i (
      x,
      d,
      s
  );
endmodule
module x_input_weak_3_top;
  bit d = 0, b = 1;
  wire p;
  wire s;
  x_input_weak_3_mid2 m (
      p,
      d,
      s
  );
  x_input_weak_3_sibling j (
      p,
      b
  );
endmodule

// perbit/force_0.sv
module p_force_0_leaf (
    input wire [1:0] p,
    input wire d,
    output wire readback
);
  assign p[0] = d;
  assign readback = p[0];
endmodule
module p_force_0_top;
  bit d = 0;
  wire [1:0] p;
  wire readback;
  p_force_0_leaf i (
      p,
      d,
      readback
  );
  initial begin
    #1;
    force p[0] = 1'b1;
    #2;
    release p[0];
  end
endmodule

// perbit/force_1.sv
module p_force_1_leaf (
    input wire [1:0] p,
    input wire d,
    output wire readback
);
  assign p[0] = d;
  assign readback = p[0];
endmodule
module p_force_1_top;
  bit d = 0;
  wire [1:0] p;
  wire readback;
  p_force_1_leaf i (
      p,
      d,
      readback
  );
  initial begin
    #1;
    force p[1] = 1'b1;
    #2;
    release p[1];
  end
endmodule

// perbit/pin_0.sv
module p_pin_0_leaf (
    input wire [1:0] p,
    input wire d,
    output wire readback
);
  assign p[0] = d;
  assign readback = p[0];
endmodule
module p_pin_0_weak_leaf (
    output wire q,
    input wire d
);
  assign (weak0, weak1) q = ~d;
endmodule
module p_pin_0_top;
  bit d = 0;
  wire [1:0] p;
  wire readback;
  p_pin_0_leaf i (
      p,
      d,
      readback
  );
  p_pin_0_weak_leaf w (
      p[0],
      d
  );
endmodule

// perbit/pin_1.sv
module p_pin_1_leaf (
    input wire [1:0] p,
    input wire d,
    output wire readback
);
  assign p[0] = d;
  assign readback = p[0];
endmodule
module p_pin_1_weak_leaf (
    output wire q,
    input wire d
);
  assign (weak0, weak1) q = ~d;
endmodule
module p_pin_1_top;
  bit d = 0;
  wire [1:0] p;
  wire readback;
  p_pin_1_leaf i (
      p,
      d,
      readback
  );
  p_pin_1_weak_leaf w (
      p[1],
      d
  );
endmodule

// perbit/pull_0.sv
module p_pull_0_leaf (
    input wire [1:0] p,
    input wire d,
    output wire readback
);
  assign p[0] = d;
  assign readback = p[0];
endmodule
module p_pull_0_top;
  bit d = 0;
  wire [1:0] p;
  wire readback;
  p_pull_0_leaf i (
      p,
      d,
      readback
  );
  pullup (p[0]);
endmodule

// perbit/pull_1.sv
module p_pull_1_leaf (
    input wire [1:0] p,
    input wire d,
    output wire readback
);
  assign p[0] = d;
  assign readback = p[0];
endmodule
module p_pull_1_top;
  bit d = 0;
  wire [1:0] p;
  wire readback;
  p_pull_1_leaf i (
      p,
      d,
      readback
  );
  pullup (p[1]);
endmodule

// perbit/release_0.sv
module p_release_0_leaf (
    input wire [1:0] p,
    input wire d,
    output wire readback
);
  assign p[0] = d;
  assign readback = p[0];
endmodule
module p_release_0_top;
  bit d = 0;
  wire [1:0] p;
  wire readback;
  p_release_0_leaf i (
      p,
      d,
      readback
  );
  initial begin
    #3;
    release p[0];
  end
endmodule

// perbit/release_1.sv
module p_release_1_leaf (
    input wire [1:0] p,
    input wire d,
    output wire readback
);
  assign p[0] = d;
  assign readback = p[0];
endmodule
module p_release_1_top;
  bit d = 0;
  wire [1:0] p;
  wire readback;
  p_release_1_leaf i (
      p,
      d,
      readback
  );
  initial begin
    #3;
    release p[1];
  end
endmodule

// perbit/strength_0.sv
module p_strength_0_leaf (
    input wire [1:0] p,
    input wire d,
    output wire readback
);
  assign p[0] = d;
  assign readback = p[0];
endmodule
module p_strength_0_top;
  bit d = 0;
  wire [1:0] p;
  wire readback;
  p_strength_0_leaf i (
      p,
      d,
      readback
  );
  assign (weak0, weak1) p[0] = ~d;
endmodule

// perbit/strength_1.sv
module p_strength_1_leaf (
    input wire [1:0] p,
    input wire d,
    output wire readback
);
  assign p[0] = d;
  assign readback = p[0];
endmodule
module p_strength_1_top;
  bit d = 0;
  wire [1:0] p;
  wire readback;
  p_strength_1_leaf i (
      p,
      d,
      readback
  );
  assign (weak0, weak1) p[1] = ~d;
endmodule

// A force of the net of one instance tells of the driver of the port of both instances, but not
// of another port connected only to the net of the other instance
module g7_leaf (
    input wire x,
    input wire d
);
  assign x = d;
endmodule
module g7_side (
    input wire y,
    input wire d
);
  assign y = d;
endmodule
module g7_top;
  bit d = 1'b0;
  wire na, nb;
  g7_leaf u1 (
      na,
      d
  );
  g7_leaf u2 (
      nb,
      d
  );
  g7_side s (
      nb,
      d
  );
  initial begin
    #1;
    force na = 1'b1;
    #1;
    release na;
  end
endmodule

// A port driven inside and connected to a net that another port drives with a strength
module g4_weak (
    input wire x
);
  assign (weak0, weak1) x = 1'b1;
endmodule
module g4_plain (
    input wire y,
    input wire d
);
  assign y = d;
endmodule
module g4_top;
  bit d = 1'b0;
  wire n;
  g4_weak w (n);
  g4_plain p (
      n,
      d
  );
endmodule

// A port driven inside and connected to the port of an instance inside, below a forced net
module g5_leaf (
    input wire x,
    input wire d
);
  assign x = d;
endmodule
module g5_mid (
    input wire x,
    input wire d
);
  assign x = d;
  g5_leaf l (
      x,
      d
  );
endmodule
module g5_top;
  bit d = 1'b0;
  wire n;
  g5_mid m (
      n,
      d
  );
  initial begin
    #1;
    force n = 1'b1;
    #1;
    release n;
  end
endmodule

// A port written by an output port connection of an instance inside, of no strength
module g6_out (
    output wire o,
    input wire d
);
  assign o = d;
endmodule
module g6_mid (
    input wire x,
    input wire d
);
  g6_out c (
      x,
      d
  );
endmodule
module g6_top;
  bit d = 1'b0;
  wire n;
  g6_mid m (
      n,
      d
  );
endmodule

// A port driven inside and connected to a net that an output port of another instance drives,
// of no strength
module g8_out (
    output wire o
);
  assign o = 1'b1;
endmodule
module g8_drv (
    input wire p,
    input wire d
);
  assign p = d;
endmodule
module g8_top;
  bit d = 1'b0;
  wire n;
  g8_drv i (
      n,
      d
  );
  g8_out j (n);
endmodule

module t;
  x_inout_force_1_top u_x_inout_force_1_top ();
  x_inout_force_3_top u_x_inout_force_3_top ();
  x_inout_pull_1_top u_x_inout_pull_1_top ();
  x_inout_pull_3_top u_x_inout_pull_3_top ();
  x_inout_select_1_top u_x_inout_select_1_top ();
  x_inout_select_3_top u_x_inout_select_3_top ();
  x_inout_supply_1_top u_x_inout_supply_1_top ();
  x_inout_supply_3_top u_x_inout_supply_3_top ();
  x_inout_weak_1_top u_x_inout_weak_1_top ();
  x_inout_weak_3_top u_x_inout_weak_3_top ();
  x_input_force_1_top u_x_input_force_1_top ();
  x_input_force_3_top u_x_input_force_3_top ();
  x_input_pull_1_top u_x_input_pull_1_top ();
  x_input_pull_3_top u_x_input_pull_3_top ();
  x_input_select_1_top u_x_input_select_1_top ();
  x_input_select_3_top u_x_input_select_3_top ();
  x_input_supply_1_top u_x_input_supply_1_top ();
  x_input_supply_3_top u_x_input_supply_3_top ();
  x_input_weak_1_top u_x_input_weak_1_top ();
  x_input_weak_3_top u_x_input_weak_3_top ();
  p_force_0_top u_p_force_0_top ();
  p_force_1_top u_p_force_1_top ();
  p_pin_0_top u_p_pin_0_top ();
  p_pin_1_top u_p_pin_1_top ();
  p_pull_0_top u_p_pull_0_top ();
  p_pull_1_top u_p_pull_1_top ();
  p_release_0_top u_p_release_0_top ();
  p_release_1_top u_p_release_1_top ();
  p_strength_0_top u_p_strength_0_top ();
  p_strength_1_top u_p_strength_1_top ();
  g7_top u_g7_top ();
  g4_top u_g4_top ();
  g5_top u_g5_top ();
  g6_top u_g6_top ();
  g8_top u_g8_top ();
endmodule
