// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A generic interface port takes the modport its connection names (IEEE 1800-2023 25.5)

interface ifc;
  int a;
  int b;
  modport ren(input .a(b));
  modport add(input .v(b));
  modport m1(input .w(a));
  modport m2(input .w(b));
  modport wr(output .a(b));
endinterface

module rd_a (
    interface p,
    output int o
);
  assign o = p.a;
endmodule

module rd_v (
    interface p,
    output int o
);
  assign o = p.v;
endmodule

module rd_w (
    interface p,
    output int o
);
  assign o = p.w;
endmodule

module wr_a (
    interface p,
    input int v
);
  assign p.a = v;
endmodule

// A generic interface port naming its own modport, connected with and without it
module rd_ren (
    interface.ren p,
    output int o
);
  assign o = p.a;
endmodule

module holder;
  ifc i ();
endmodule

// Through an interface port of the module making the connection, to a port naming its own
// modport, with and without it
module fwd_own (
    ifc q,
    output int o1,
    output int o2
);
  rd_ren u1 (
      .p(q),
      .o(o1)
  );
  rd_ren u2 (
      .p(q.ren),
      .o(o2)
  );
endmodule

// Through an interface port of the module making the connection
module fwd (
    ifc q,
    output int o
);
  rd_a u (
      .p(q.ren),
      .o(o)
  );
endmodule

module t;
  ifc i ();
  int o_ren, o_add, o_m1, o_m2;
  rd_a u_ren (
      .p(i.ren),
      .o(o_ren)
  );
  rd_v u_add (
      .p(i.add),
      .o(o_add)
  );
  rd_w u_m1 (
      .p(i.m1),
      .o(o_m1)
  );
  rd_w u_m2 (
      .p(i.m2),
      .o(o_m2)
  );
  initial begin
    for (int n = 1; n < 4; ++n) begin
      i.a = n * 3;
      i.b = n * 5;
      #1;
      `checkd(o_ren, n * 5);
      `checkd(o_add, n * 5);
      `checkd(o_m1, n * 3);
      `checkd(o_m2, n * 5);
    end
  end

  holder h ();
  int o_hier;
  rd_a u_hier (
      .p(t.h.i.ren),
      .o(o_hier)
  );
  initial begin
    for (int n = 1; n < 4; ++n) begin
      h.i.a = n * 7;
      h.i.b = n * 11;
      #1;
      `checkd(o_hier, n * 11);
    end
  end

  ifc ia[2] ();
  int o_arr;
  rd_a u_arr (
      .p(ia[1].ren),
      .o(o_arr)
  );
  initial begin
    for (int n = 1; n < 4; ++n) begin
      ia[1].a = n * 13;
      ia[1].b = n * 17;
      #1;
      `checkd(o_arr, n * 17);
    end
  end

  ifc iq ();
  int o_fwd;
  fwd u_fwd (
      .q(iq),
      .o(o_fwd)
  );
  initial begin
    for (int n = 1; n < 4; ++n) begin
      iq.a = n * 19;
      iq.b = n * 23;
      #1;
      `checkd(o_fwd, n * 23);
    end
  end

  ifc iw ();
  int v_wr = 0;
  wr_a u_wr (
      .p(iw.wr),
      .v(v_wr)
  );
  initial begin
    for (int n = 1; n < 4; ++n) begin
      v_wr = n * 29;
      #1;
      `checkd(iw.b, n * 29);
      `checkd(iw.a, 0);
    end
  end

  ifc io ();
  int o_own1, o_own2;
  rd_ren u_own1 (
      .p(io),
      .o(o_own1)
  );
  rd_ren u_own2 (
      .p(io.ren),
      .o(o_own2)
  );
  ifc ifo ();
  int o_fwd1, o_fwd2;
  fwd_own u_fwd_own (
      .q(ifo),
      .o1(o_fwd1),
      .o2(o_fwd2)
  );
  initial begin
    io.b = 77;
    ifo.b = 78;
    #1;
    `checkd(o_own1, 77);
    `checkd(o_own2, 77);
    `checkd(o_fwd1, 78);
    `checkd(o_fwd2, 78);
  end

  initial begin
    #5;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
