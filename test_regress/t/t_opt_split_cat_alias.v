// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A wide concatenation assigned to a member written through a class or interface handle, where
// the value or the index of the target reads the same member through another handle that refers
// to the same object or interface (IEEE 1800-2023 10.4.1, 11.5.1)

interface ifc;
  logic [255:0] d = 0;
endinterface

class Box;
  bit [94:0] d = 0;
  bit [94:0] e = 0;
  bit [94:0] arr[2];
  bit [94:0] m2[2][2];
  function automatic void swap_from(Box o);
    d = {o.d[46:0], o.d[94:47]};
  endfunction
  function automatic void shift_from(Box o);
    d = o.d << 33;
  endfunction
endclass

class Sel;
  virtual ifc lanes[2];
  virtual ifc a;
  Box boxes[2];
  Box b;
  function automatic void write_lane();
    lanes[a.d[0]].d = {a.d[255:1] + 255'h1, 1'b1};
  endfunction
  function automatic void write_box();
    boxes[b.d[0]].d = {b.d[94:1] + 94'h1, 1'b1};
  endfunction
  function automatic void write_lane_from(logic [255:0] v);
    lanes[a.d[0]].d = {v[255:1], 1'b1};
  endfunction
  function automatic void write_box_from(bit [94:0] v);
    boxes[b.d[0]].d = {v[94:1], 1'b1};
  endfunction
endclass

module t;
  ifc k0 ();
  ifc k1 ();
  ifc n0 ();
  ifc w0 ();

  function automatic bit [94:0] rnd();
    bit [95:0] r;
    r = 96'($urandom);
    r = (r << 32) | 96'($urandom);
    r = (r << 32) | 96'($urandom);
    return r[94:0];
  endfunction

  // Test: the interface written is the one the index selects before the write
  initial begin
    Sel s;
    s = new;
    s.lanes[0] = k0;
    s.lanes[1] = k1;
    s.a = k0;
    s.write_lane();
    `checkh(k0.d, 256'h3);
    `checkh(k1.d, 256'h0);
    // Only the index reads the member
    k0.d = 0;
    s.write_lane_from(256'h4);
    `checkh(k0.d, 256'h5);
    `checkh(k1.d, 256'h0);
    // The handle the index does not select is null
    s.lanes[0] = n0;
    s.lanes[1] = null;
    s.a = n0;
    s.write_lane();
    `checkh(n0.d, 256'h3);
  end

  // Test: the class object written is the one the index selects before the write
  initial begin
    Sel s;
    Box b0;
    Box b1;
    s = new;
    b0 = new;
    b1 = new;
    s.boxes[0] = b0;
    s.boxes[1] = b1;
    s.b = b0;
    s.write_box();
    `checkh(b0.d, 95'h3);
    `checkh(b1.d, 95'h0);
    // Only the index reads the member
    b0.d = 0;
    s.write_box_from(95'h4);
    `checkh(b0.d, 95'h5);
    `checkh(b1.d, 95'h0);
    // The handle the index does not select is null
    b0.d = 0;
    s.boxes[1] = null;
    s.write_box();
    `checkh(b0.d, 95'h3);
  end

  // Test: the value reads the member being written, through another handle
  initial begin
    Box x;
    Box y;
    bit [94:0] old;
    x = new;
    y = x;
    for (int i = 0; i < 3; ++i) begin
      x.d = {i[14:0], 80'h1234_5678_9abc_def0_1357} ^ {95{i[0]}};
      old = x.d;
      y.d = {x.d[46:0], x.d[94:47]};
      `checkh(x.d, {old[46:0], old[94:47]});
      // Written directly, read through a handle
      old = x.d;
      x.swap_from(y);
      `checkh(x.d, {old[46:0], old[94:47]});
      // A shift, read through a handle
      old = x.d;
      x.shift_from(y);
      `checkh(x.d, old << 33);
      old = x.d;
      y.d = x.d >> 33;
      `checkh(x.d, old >> 33);
      // Another member, not the one written
      x.e = {x.d[46:0], x.d[94:47]};
      `checkh(x.e, {x.d[46:0], x.d[94:47]});
      // A variable that no handle refers to
      old = {x.d[46:0], x.d[94:47]};
      `checkh(old, x.e);
    end
  end

  // Test: the value reads the interface member being written, through another handle
  initial begin
    virtual ifc v;
    virtual ifc u;
    logic [255:0] old;
    v = w0;
    u = w0;
    w0.d = {
      64'h1111_2222_3333_4444,
      64'h5555_6666_7777_8888,
      64'h9999_aaaa_bbbb_cccc,
      64'hdddd_eeee_ffff_0123
    };
    old = w0.d;
    v.d = {u.d[127:0], u.d[255:128]};
    `checkh(w0.d, {old[127:0], old[255:128]});
  end

  // Test: an element or a part of the member written, read through another handle
  initial begin
    Box x;
    Box y;
    bit [94:0] old0;
    bit [94:0] old1;
    x = new;
    y = x;
    for (int i = 0; i < 4; ++i) begin
      x.arr[0] = rnd();
      x.arr[1] = rnd();
      x.m2[1][0] = rnd();
      x.d = rnd();
      // An element at a constant index
      old0 = x.arr[0];
      y.arr[0] = {x.arr[0][46:0], x.arr[0][94:47]};
      `checkh(x.arr[0], {old0[46:0], old0[94:47]});
      // An element of two dimensions
      old0 = x.m2[1][0];
      y.m2[1][0] = {x.m2[1][0][46:0], x.m2[1][0][94:47]};
      `checkh(x.m2[1][0], {old0[46:0], old0[94:47]});
      // An element whose index reads the element the value reads
      old0 = x.arr[0];
      old1 = x.arr[1];
      y.arr[x.arr[0][0]] = {x.arr[0][94:1] + 94'h1, 1'b1};
      `checkh(x.arr[old0[0]], {old0[94:1] + 94'h1, 1'b1});
      `checkh(x.arr[!old0[0]], old0[0] ? old0 : old1);
      // A part of the member
      old0 = x.d;
      y.d[94:1] = {x.d[46:0], x.d[94:48]};
      `checkh(x.d, {old0[46:0], old0[94:48], old0[0]});
    end
  end

  initial begin
    #1;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
