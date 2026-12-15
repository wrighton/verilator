// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

interface class Getter;
endclass

interface class Named;
endclass

class Impl implements Getter;
  rand int m_x;
  constraint c_x {m_x < 5;}
endclass

class Multi implements Getter, Named;
  rand int m_y;
  constraint c_y {m_y < 5;}
endclass

interface class Deep;
endclass

class Shallow implements Deep;
  rand int m_s;
endclass

class Deeper extends Shallow;
  constraint c_s {m_s < 5;}
endclass

typedef struct {rand Getter m_h;} getter_s;

typedef struct {rand Impl m_h;} impl_s;

class Holder;
  // Unsupported: Getter is implemented by Impl, which has constraints
  rand Getter m_getter;
  rand Getter m_getters[2];
  // Unsupported: Named is implemented by Multi, which has constraints
  rand Named m_named;
  // Unsupported: Deep is implemented by Shallow, which Deeper with constraints extends
  rand Deep m_deep;
  rand Shallow m_shallow;
  // Unsupported: holds a Getter handle
  rand getter_s m_struct;
  // Unsupported: holds an Impl handle in a struct
  rand impl_s m_impl_struct;
endclass

module t;
  initial begin
    static Holder holder = new;
    static Impl impl = new;
    static Getter getter = impl;
    holder.m_getter = impl;
    void'(holder.randomize());
    // Unsupported: Getter is implemented by Impl, which has constraints
    void'(getter.randomize());
  end
endmodule
