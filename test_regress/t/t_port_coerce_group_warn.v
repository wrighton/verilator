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

// A port driven inside and connected to a net that a port of another instance only reads, inside
// which the net is forced, pulled, or of another net type
module g9_drv_force (
    input wire p,
    input logic d
);
  assign p = d;
endmodule
module g9_drv_pull (
    input wire p,
    input logic d
);
  assign p = d;
endmodule
module g9_drv_tri1 (
    input wire p,
    input logic d
);
  assign p = d;
endmodule
module g9_drv_wand (
    input wire p,
    input logic d
);
  assign p = d;
endmodule
module g9_drv_wor (
    input wire p,
    input logic d
);
  assign p = d;
endmodule
module g9_force (
    input wire q
);
  initial begin
    #1;
    force q = 1'b1;
    #1;
    release q;
  end
endmodule
module g9_pull (
    input wire q
);
  pullup (q);
endmodule
module g9_tri1 (
    input tri1 q
);
endmodule
module g9_wand (
    input wand q
);
endmodule
module g9_wor (
    input wor q
);
endmodule
module g9_top;
  logic d = 1'b0;
  wire n_force, n_pull, n_tri1, n_wand, n_wor;
  g9_drv_force u_force (
      n_force,
      d
  );
  g9_force o_force (n_force);
  g9_drv_pull u_pull (
      n_pull,
      d
  );
  g9_pull o_pull (n_pull);
  g9_drv_tri1 u_tri1 (
      n_tri1,
      d
  );
  g9_tri1 o_tri1 (n_tri1);
  g9_drv_wand u_wand (
      n_wand,
      d
  );
  g9_wand o_wand (n_wand);
  g9_drv_wor u_wor (
      n_wor,
      d
  );
  g9_wor o_wor (n_wor);
endmodule

// A port driven inside and connected to a whole net that a port of another instance also drives
// inside through a select or a concatenation, also with an element of an unpacked array
module g10_drv_sel (
    input wire [1:0] p,
    input logic [1:0] d
);
  assign p = d;
endmodule
module g10_drv_cat (
    input wire [1:0] p,
    input logic [1:0] d
);
  assign p = d;
endmodule
module g10_part (
    input wire q,
    input logic d
);
  // verilator lint_off ASSIGNIN
  assign q = d;
  // verilator lint_on ASSIGNIN
endmodule
module g10_part2 (
    input wire [2:0] q,
    input logic [2:0] d
);
  // verilator lint_off ASSIGNIN
  assign q = d;
  // verilator lint_on ASSIGNIN
endmodule
module g10_drv_arr (
    input wire p,
    input logic d
);
  assign p = d;
endmodule
module g10_part3 (
    input wire [1:0] q,
    input logic [1:0] d
);
  // verilator lint_off ASSIGNIN
  assign q = d;
  // verilator lint_on ASSIGNIN
endmodule
module g10_top;
  logic [2:0] d = 3'b000;
  wire [1:0] n_sel, n_cat;
  wire n_other;
  g10_drv_sel u_sel (
      n_sel,
      d[1:0]
  );
  g10_part o_sel (
      n_sel[1],
      d[2]
  );
  g10_drv_cat u_cat (
      n_cat,
      d[1:0]
  );
  wire n_arr[2];
  wire n_arr_other;
  g10_drv_arr u_arr (
      n_arr_other,
      d[0]
  );
  g10_part3 o_arr (
      {n_arr[0], n_arr_other},
      d[1:0]
  );
  g10_part2 o_cat (
      {n_other, n_cat},
      d
  );
endmodule

// A port driven inside and connected to a net that a port of another instance reads, inside
// which the net is aliased to a net with a weak driver, or which the port reads through a cast
// and forces or pulls
module g11_drv_alias (
    input wire p,
    input logic d
);
  assign p = d;
endmodule
module g11_alias (
    input wire q
);
  wire m;
  alias q = m;
  assign (weak0, weak1) m = 1'b1;
endmodule
module g11_drv_cast (
    input wire p,
    input logic d
);
  assign p = d;
endmodule
module g11_drv_signed (
    input wire p,
    input logic d
);
  assign p = d;
endmodule
module g11_drv_castp (
    input wire p,
    input logic d
);
  assign p = d;
endmodule
module g11_pull (
    input wire q
);
  pullup (q);
endmodule
module g11_force (
    input wire q
);
  initial begin
    #1;
    force q = 1'b1;
    #1;
    release q;
  end
endmodule
module g11_top;
  logic d = 1'b0;
  wire n_alias, n_cast, n_signed;
  g11_drv_alias u_alias (
      n_alias,
      d
  );
  g11_alias o_alias (n_alias);
  g11_drv_cast u_cast (
      n_cast,
      d
  );
  g11_force o_cast (logic'(n_cast));
  g11_drv_signed u_signed (
      n_signed,
      d
  );
  g11_force o_signed ($signed(n_signed));
  wire n_castp;
  g11_drv_castp u_castp (
      n_castp,
      d
  );
  g11_pull o_castp (logic'(n_castp));
endmodule

// A port driven inside and connected to a net that a port of another instance, forced and
// released, reads through a conditional of a constant condition or a conversion
module g12_drv_use (
    input wire [7:0] p,
    input logic [7:0] d
);
  assign p = d;
endmodule
module g12_drv_one (
    input wire [7:0] p,
    input logic [7:0] d
);
  assign p = d;
endmodule
module g12_drv_eq (
    input wire [7:0] p,
    input logic [7:0] d
);
  assign p = d;
endmodule
module g12_drv_int (
    input wire [7:0] p,
    input logic [7:0] d
);
  assign p = d;
endmodule
module g12_drv_xref (
    input wire [7:0] p,
    input logic [7:0] d
);
  assign p = d;
endmodule
module g12_force #(
    parameter int W = 8
) (
    input wire [W-1:0] q
);
  initial begin
    #1;
    force q = '1;
    #1;
    release q;
  end
endmodule
module g12_top;
  localparam bit USE = 1'b1;
  localparam int P = 1;
  logic [7:0] d = 8'h5a;
  wire [7:0] n_use, n_one, n_eq, n_int;
  g12_drv_use u_use (
      n_use,
      d
  );
  g12_force o_use (USE ? n_use : 8'h00);
  g12_drv_one u_one (
      n_one,
      d
  );
  g12_force o_one (1 ? n_one : '0);
  g12_drv_eq u_eq (
      n_eq,
      d
  );
  g12_force o_eq (P == 1 ? n_eq : ~n_eq);
  g12_drv_int u_int (
      n_int,
      d
  );
  g12_force #(.W(32)) o_int (int'(n_int));
  wire [7:0] n_xref;
  g12_drv_xref u_xref (
      n_xref,
      d
  );
  g12_force o_xref (USE ? g12_top.n_xref : 8'h00);
endmodule

// A port driven inside whose bits are numbered other than those of its connection, which has
// another driver, also through a type definition, a parameter, or a dimension of several
typedef logic [8:1] g13_off_t;
module g13_off (
    input wire [15:8] p,
    input logic en
);
  assign p = en ? 8'ha5 : 8'hzz;
endmodule
module g13_typedef (
    input wire g13_off_t p,
    input logic en
);
  assign p = en ? 8'ha5 : 8'hzz;
endmodule
module g13_param #(
    parameter int L = 8
) (
    input wire [L+7:L] p,
    input logic en
);
  assign p = en ? 8'ha5 : 8'hzz;
endmodule
module g13_multi (
    input wire [1:0][7:4] p,
    input logic en
);
  assign p = en ? 8'ha5 : 8'hzz;
endmodule
// A port driven inside through a MOS switch from a net of a weak driver, which the switch passes
// on, and a net another instance drives that a switch drives from a weak net too
module g13_nmos (
    input wire p
);
  wire m;
  assign (weak0, weak1) m = 1'b1;
  nmos (p, m, 1'b1);
endmodule
module g13_pmos (
    input wire p
);
  wire m;
  assign (weak0, weak1) m = 1'b1;
  pmos (p, m, 1'b0);
endmodule
module g13_cmos (
    input wire p
);
  wire m;
  assign (weak0, weak1) m = 1'b1;
  cmos (p, m, 1'b1, 1'b0);
endmodule
// A port driven through two switches, the one driving it declared first, from a net of a weak
// driver, and through a switch from a tri1 net, whose pull the switch passes on
module g13_chain (
    input wire p
);
  wire m2;
  wire m;
  nmos (p, m2, 1'b1);
  nmos (m2, m, 1'b1);
  assign (weak0, weak1) m = 1'b1;
endmodule
module g13_tri1 (
    input wire p
);
  tri1 m;
  nmos (p, m, 1'b1);
endmodule
// A port driven through a switch from a port it reads, connected to a pulled net
module g13_group (
    input wire q,
    input wire p
);
  nmos (p, q, 1'b1);
endmodule
// A port driving the net a switch drives
module g13_spread (
    input wire o,
    input logic e
);
  assign o = e ? 1'b0 : 1'bz;
endmodule
module g13_drv_sw (
    input wire p,
    input logic d
);
  assign p = d;
endmodule
module g13_top;
  logic en = 1'b0;
  logic e2 = 1'b1;
  wire [7:0] n_off, n_typedef, n_param, n_multi;
  assign n_off = e2 ? 8'h5a : 8'hzz;
  assign n_typedef = e2 ? 8'h5a : 8'hzz;
  assign n_param = e2 ? 8'h5a : 8'hzz;
  assign n_multi = e2 ? 8'h5a : 8'hzz;
  g13_off u_off (
      n_off,
      en
  );
  g13_typedef u_typedef (
      n_typedef,
      en
  );
  g13_param u_param (
      n_param,
      en
  );
  g13_multi u_multi (
      n_multi,
      en
  );
  wire n_nmos, n_pmos, n_cmos, n_sw, m_sw;
  assign n_nmos = en ? 1'b0 : 1'bz;
  assign n_pmos = en ? 1'b0 : 1'bz;
  assign n_cmos = en ? 1'b0 : 1'bz;
  g13_nmos u_nmos (n_nmos);
  g13_pmos u_pmos (n_pmos);
  g13_cmos u_cmos (n_cmos);
  wire n_chain, n_tri1;
  assign n_chain = en ? 1'b0 : 1'bz;
  assign n_tri1 = en ? 1'b0 : 1'bz;
  g13_chain u_chain (n_chain);
  g13_tri1 u_tri1 (n_tri1);
  wire n_gq, n_gp;
  pullup (n_gq);
  assign n_gp = en ? 1'b0 : 1'bz;
  g13_group u_group (
      .q(n_gq),
      .p(n_gp)
  );
  wire n_sq, n_sp;
  pullup (n_sq);
  g13_group u_spread_sw (
      .q(n_sq),
      .p(n_sp)
  );
  g13_spread u_spread (
      .o(n_sp),
      .e(en)
  );
  assign (weak0, weak1) m_sw = 1'b1;
  nmos (n_sw, m_sw, 1'b1);
  g13_drv_sw u_sw (
      n_sw,
      en
  );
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
  g9_top u_g9_top ();
  g10_top u_g10_top ();
  g11_top u_g11_top ();
  g12_top u_g12_top ();
  g13_top u_g13_top ();
endmodule
