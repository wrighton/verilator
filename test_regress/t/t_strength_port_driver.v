// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module weak_out (
    input d,
    output wire o
);
  assign (weak0, weak1) o = d;
endmodule

module strong_out (
    input d,
    output wire o
);
  assign o = d;
endmodule

module pass_out (
    input d,
    output wire o
);
  weak_out u (
      .d(d),
      .o(o)
  );
endmodule

module weak_bus_out (
    input [6:0] d,
    output wire [6:0] o
);
  assign (weak0, weak1) o = d;
endmodule

module pull_wrap_out (
    input d,
    input e,
    output tri o
);
  weak_out u (
      .d(e),
      .o(o)
  );
  assign (pull0, pull1) o = d;
endmodule

module pull_out (
    input d,
    output wire o
);
  assign (pull0, pull1) o = d;
endmodule

module two_port_out (
    input d,
    input e,
    output tri o
);
  weak_out u (
      .d(e),
      .o(o)
  );
  pull_out v (
      .d(d),
      .o(o)
  );
endmodule

module t (
    input clk
);
  int cyc = 0;
  wire p = cyc[0];
  wire q = cyc[1];

  // Test: a strong assignment before the instance beats a weak output port
  tri a;
  assign (strong0, strong1) a = p;
  weak_out ua (
      .d(q),
      .o(a)
  );

  // Test: a strong assignment after the instance beats a weak output port
  tri b;
  weak_out ub (
      .d(q),
      .o(b)
  );
  assign (strong0, strong1) b = p;

  // Test: a strong output port beats a weak assignment, in both orders
  tri c1;
  assign (weak0, weak1) c1 = p;
  strong_out uc1 (
      .d(q),
      .o(c1)
  );
  tri c2;
  strong_out uc2 (
      .d(q),
      .o(c2)
  );
  assign (weak0, weak1) c2 = p;

  // Test: output ports of different strengths, in both orders
  tri e1;
  strong_out ue1s (
      .d(q),
      .o(e1)
  );
  weak_out ue1w (
      .d(p),
      .o(e1)
  );
  tri e2;
  weak_out ue2w (
      .d(p),
      .o(e2)
  );
  strong_out ue2s (
      .d(q),
      .o(e2)
  );

  // Test: a pull beats a weak driver through two ports
  tri f;
  assign (pull0, pull1) f = p;
  pass_out uf (
      .d(q),
      .o(f)
  );

  // Test: a strong assignment beats a weak output port, for each bit of a bus
  tri [6:0] h;
  weak_bus_out uh (
      .d(cyc[6:0]),
      .o(h)
  );
  assign (strong0, strong1) h = ~cyc[6:0];

  // Test: a port whose pull driver beats its weak one, against a strong and a weak assignment
  tri k1;
  pull_wrap_out uk1 (
      .d(p),
      .e(q),
      .o(k1)
  );
  assign k1 = ~p;
  tri k2;
  assign (weak0, weak1) k2 = ~p;
  pull_wrap_out uk2 (
      .d(p),
      .e(q),
      .o(k2)
  );

  // Test: a port whose pull port beats its weak port, against a strong assignment
  tri k3;
  assign k3 = ~p;
  two_port_out uk3 (
      .d(p),
      .e(q),
      .o(k3)
  );

  always @(posedge clk) begin
    cyc <= cyc + 1;
    `checkh(a, p);
    `checkh(b, p);
    `checkh(c1, q);
    `checkh(c2, q);
    `checkh(e1, q);
    `checkh(e2, q);
    `checkh(f, p);
    `checkh(h, ~cyc[6:0]);
    `checkh(k1, ~p);
    `checkh(k2, p);
    `checkh(k3, ~p);
    if (cyc == 9) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
