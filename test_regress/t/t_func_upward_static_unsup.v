// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module sub;
  function int g();
    return f.x + f.b.y;
  endfunction
endmodule

// Also from an instance of a module that is not the top
module sub2;
  function int g();
    return f.x + st.si;
  endfunction
endmodule

module mid;
  sub2 u ();
  task st(input int si);
  endtask
  function int f();
    static int x = 5;
    return x;
  endfunction
endmodule

// A static variable of an automatic function
module sub3;
  function int g();
    return af.vs;
  endfunction
endmodule

// Instances of a module under modules whose functions of the name differ in lifetime: reported
// as unsupported for each, as the name links to the function of only one of them
module two_a;
  function int g();
    return f.x;
  endfunction
endmodule
module two_b;
  function int g();
    return f.x;
  endfunction
endmodule
module two_c;
  function int g();
    return f.x;
  endfunction
endmodule

module two_d;
  function int g();
    return f.x;
  endfunction
endmodule
module two_e;
  function int g();
    return f.x;
  endfunction
endmodule

// As auto_f and static_f, declared in the other order
module static_g #(
    parameter int N = 0
);
  if (N == 0) begin : g_d
    two_d u ();
  end
  if (N == 1) begin : g_e
    two_e u ();
  end
  function int f();
    static int x = 3;
    return x;
  endfunction
endmodule

module auto_g #(
    parameter int N = 0
);
  if (N == 0) begin : g_d
    two_d u ();
  end
  if (N == 1) begin : g_e
    two_e u ();
  end
  function automatic int f();
    int x = 4;
    return x;
  endfunction
endmodule

module auto_f #(
    parameter int N = 0
);
  if (N == 0) begin : g_a
    two_a u ();
  end
  if (N == 1) begin : g_b
    two_b u ();
  end
  if (N == 2) begin : g_c
    two_c u ();
  end
  function automatic int f();
    int x = 1;
    return x;
  endfunction
endmodule

module static_f #(
    parameter int N = 0
);
  if (N == 0) begin : g_a
    two_a u ();
  end
  if (N == 1) begin : g_b
    two_b u ();
  end
  if (N == 2) begin : g_c
    two_c u ();
  end
  function int f();
    static int x = 2;
    return x;
  endfunction
endmodule

module t;
  mid m ();
  sub u ();
  sub3 u3 ();
  // The automatic one first, the static one first, and the static one first and last
  auto_f #(0) a_a ();
  static_f #(0) s_a ();
  static_f #(1) s_b ();
  auto_f #(1) a_b ();
  static_f #(2) s_c1 ();
  auto_f #(2) a_c ();
  static_f #(2) s_c2 ();
  auto_g #(0) a_d ();
  static_g #(0) s_d ();
  static_g #(1) s_e ();
  auto_g #(1) a_e ();
  function automatic int af();
    static int vs = 6;
    return vs;
  endfunction
  function int f();
    static int x = 3;
    begin : b
      static int y = 4;
    end
    return x;
  endfunction
endmodule
