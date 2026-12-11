// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Forced members of interfaces that are not packed, read through virtual interfaces

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0)
`define checkr(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got=%f exp=%f\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0)
// verilog_format: on

typedef struct {
  logic [6:0] x;
  logic [6:0] y;
} inner_t;

typedef struct {
  logic [7:0] tag;
  logic [38:0] data;
  inner_t in;
} item_t;

typedef logic [6:0] elems_t[5:2];

typedef struct {
  logic [6:0] arr[3];
  logic [6:0] z;
  logic [6:0] aa[int];
} holder_t;

interface ifc;
  real r;
  item_t item;
  elems_t elems;
  logic [6:0] grid[2:1][0:3];
  holder_t hold;
  int idx;
endinterface

class Reader;
  virtual ifc v;
  function real getR();
    return v.r;
  endfunction
  function item_t getItem();
    return v.item;
  endfunction
  function logic [38:0] getData();
    return v.item.data;
  endfunction
  function logic [7:0] getTag();
    return v.item.tag;
  endfunction
  function logic [6:0] getX();
    return v.item.in.x;
  endfunction
  function logic [6:0] getElem(int index);
    return v.elems[index];
  endfunction
  function logic [6:0] getCell(int row, int col);
    return v.grid[row][col];
  endfunction
  function logic [6:0] getHeld(int index);
    return v.hold.arr[index];
  endfunction
endclass

module t;
  localparam int CYCLES = 3;

  // Each instance forces other members
  ifc a0 ();
  ifc a1 ();
  ifc a2 ();
  logic [38:0] aData;
  logic [7:0] aTag;
  real aReal;
  logic [6:0] aElem;
  initial begin
    automatic Reader rd = new;
    virtual ifc v;
    a0.item = '{8'h10, 39'h10, '{7'h11, 7'h12}};
    a1.item = '{8'h20, 39'h20, '{7'h21, 7'h22}};
    a2.item = '{8'h30, 39'h30, '{7'h31, 7'h32}};
    a0.elems = '{7'h40, 7'h41, 7'h42, 7'h43};
    force a0.item.data = aData;
    force a1.item.tag = aTag;
    force a2.r = aReal;
    force a2.elems[3] = aElem;
    for (int cyc = 0; cyc < CYCLES; ++cyc) begin
      aData = 39'h12_3456_789a ^ 39'(cyc * 3001);
      aTag = 8'h5a ^ 8'(cyc * 17);
      aReal = 1.25 + cyc;
      aElem = 7'h33 ^ 7'(cyc * 5);
      #1;
      v = a0;
      rd.v = a0;
      `checkh(v.item.data, aData);
      `checkh(v.item.data[38:31], aData[38:31]);
      `checkh(rd.getData(), aData);
      `checkh(rd.getItem().data, aData);
      `checkh(rd.getTag(), 8'h10);
      `checkh(v.item.tag, 8'h10);
      `checkh(rd.getElem(3), 7'h42);
      v = a1;
      rd.v = a1;
      `checkh(v.item.tag, aTag);
      `checkh(rd.getTag(), aTag);
      `checkh(rd.getItem().tag, aTag);
      `checkh(rd.getItem().data, 39'h20);
      `checkh(v.item.data, 39'h20);
      v = a2;
      rd.v = a2;
      `checkr(v.r, aReal);
      `checkr(rd.getR(), aReal);
      `checkh(v.elems[3], aElem);
      `checkh(rd.getElem(3), aElem);
      `checkh(rd.getElem(2), 7'h0);
      `checkh(rd.getTag(), 8'h30);
    end
    release a0.item.data;
    release a1.item.tag;
    release a2.r;
    release a2.elems[3];
    #1;
    rd.v = a0;
    `checkh(rd.getData(), a0.item.data);
    rd.v = a1;
    `checkh(rd.getTag(), a1.item.tag);
  end

  // A force of a member within a forced member, after or before it
  ifc b0 ();
  ifc b1 ();
  inner_t bIn;
  logic [6:0] bX;
  initial begin
    automatic Reader rd = new;
    virtual ifc v;
    b0.item = '{8'h50, 39'h50, '{7'h51, 7'h52}};
    b1.item = '{8'h60, 39'h60, '{7'h61, 7'h62}};
    // Inner force over the outer force
    force b0.item.in = bIn;
    force b0.item.in.x = bX;
    // Outer force ending the inner force
    force b1.item.in.x = bX;
    force b1.item.in = bIn;
    for (int cyc = 0; cyc < CYCLES; ++cyc) begin
      bIn = '{7'h15 ^ 7'(cyc), 7'h26 ^ 7'(cyc * 3)};
      bX = 7'h37 ^ 7'(cyc * 7);
      #1;
      v = b0;
      rd.v = b0;
      `checkh(v.item.in.x, bX);
      `checkh(v.item.in.y, bIn.y);
      `checkh(rd.getX(), bX);
      `checkh(rd.getItem().in.y, bIn.y);
      `checkh(rd.getItem().in.x, bX);
      `checkh(rd.getItem().tag, 8'h50);
      v = b1;
      rd.v = b1;
      `checkh(v.item.in.x, bIn.x);
      `checkh(rd.getX(), bIn.x);
      `checkh(rd.getItem().in.y, bIn.y);
    end
  end

  // A force of the whole, and of a member over it
  ifc c0 ();
  ifc c1 ();
  item_t cItem;
  logic [7:0] cTag;
  initial begin
    automatic Reader rd = new;
    virtual ifc v;
    c1.item = '{8'h70, 39'h70, '{7'h71, 7'h72}};
    force c0.item = cItem;
    force c0.item.tag = cTag;
    force c1.item.data = 39'h7_0707_0707;
    for (int cyc = 0; cyc < CYCLES; ++cyc) begin
      cItem = '{8'h81 ^ 8'(cyc), 39'h1_8282_8282 ^ 39'(cyc), '{7'h03, 7'h04 ^ 7'(cyc)}};
      cTag = 8'h99 ^ 8'(cyc * 3);
      #1;
      v = c0;
      rd.v = c0;
      `checkh(rd.getTag(), cTag);
      `checkh(rd.getData(), cItem.data);
      `checkh(rd.getItem().data, cItem.data);
      `checkh(rd.getItem().tag, cTag);
      `checkh(v.item.in.y, cItem.in.y);
      v = c1;
      rd.v = c1;
      `checkh(rd.getItem().data, 39'h7_0707_0707);
      `checkh(rd.getItem().tag, 8'h70);
      `checkh(v.item.in.x, 7'h71);
    end
  end

  // Elements of a multidimensional array, selected at runtime
  ifc d0 ();
  ifc d1 ();
  logic [6:0] dCell;
  initial begin
    automatic Reader rd = new;
    virtual ifc v;
    for (int row = 1; row <= 2; ++row) begin
      for (int col = 0; col < 4; ++col) begin
        d0.grid[row][col] = 7'(row * 16 + col);
        d1.grid[row][col] = 7'(row * 32 + col);
      end
    end
    force d0.grid[1][2] = dCell;
    force d1.grid[2][0] = 7'h7e;
    for (int cyc = 0; cyc < CYCLES; ++cyc) begin
      dCell = 7'h25 ^ 7'(cyc * 9);
      #1;
      v = d0;
      rd.v = d0;
      for (int row = 1; row <= 2; ++row) begin
        for (int col = 0; col < 4; ++col) begin
          `checkh(rd.getCell(row, col), (row == 1 && col == 2) ? dCell : 7'(row * 16 + col));
          `checkh(v.grid[row][col], (row == 1 && col == 2) ? dCell : 7'(row * 16 + col));
        end
      end
      `checkh(v.grid[1][2][5:1], dCell[5:1]);
      v = d1;
      rd.v = d1;
      `checkh(rd.getCell(2, 0), 7'h7e);
      `checkh(v.grid[1][2], 7'h22);
      `checkh(v.grid[2][0][6:3], 4'hf);
    end
  end

  // Elements of an array in a structure, selected constantly and at runtime
  ifc e0 ();
  ifc e1 ();
  logic [6:0] eZ;
  logic [6:0] eElem;
  initial begin
    automatic Reader rd = new;
    virtual ifc v;
    e0.hold.arr = '{7'h10, 7'h11, 7'h12};
    e1.hold.arr = '{7'h20, 7'h21, 7'h22};
    e0.hold.aa[5] = 7'h15;
    force e0.hold.z = eZ;
    force e1.hold.arr[1] = eElem;
    e1.idx = 0;
    force e1.idx = 1;
    for (int cyc = 0; cyc < CYCLES; ++cyc) begin
      eZ = 7'h33 ^ 7'(cyc);
      eElem = 7'h44 ^ 7'(cyc * 3);
      #1;
      v = e0;
      rd.v = e0;
      `checkh(v.hold.z, eZ);
      `checkh(v.hold.arr[1], 7'h11);
      `checkh(v.hold.aa[5], 7'h15);
      for (int index = 0; index < 3; ++index) `checkh(rd.getHeld(index), 7'(16 + index));
      v = e1;
      rd.v = e1;
      `checkh(v.hold.arr[1], eElem);
      `checkh(v.hold.arr[v.idx], eElem);
      for (int index = 0; index < 3; ++index) begin
        `checkh(rd.getHeld(index), (index == 1) ? eElem : 7'(32 + index));
      end
    end
  end

  initial begin
    #(CYCLES + 2);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
