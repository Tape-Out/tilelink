package TlulFormalTop;

import RegIf::*;
import Tilelink::*;

interface TlulFormalIfc;
  (* always_ready, always_enabled *)
  method Action aIn(Bool av, Bit#(3) op, Bit#(2) sz, Bit#(4) src, Bit#(8) addr,
                    Bit#(4) mask, Bit#(32) data, Bool corrupt);
  (* always_ready *) method Bool     aReady;
  (* always_ready *) method Bool     dValid;
  (* always_ready *) method Bit#(3)  dOpcode;
  (* always_ready *) method Bit#(4)  dSource;
  (* always_ready *) method Bool     dDenied;
  (* always_ready *) method Bit#(32) dData;
  (* always_ready *) method Bool     dCorrupt;
  (* always_ready, always_enabled *) method Action dIn(Bool dr);
endinterface

(* synthesize *)
module mkTlulFormalTop(TlulFormalIfc);
  Reg#(Bit#(32)) word <- mkReg(32'h0);

  RegIf#(8, 32) rf = interface RegIf;
      method ActionValue#(RegRsp#(32)) access(RegReq#(8, 32) r);
        if (r.addr != 0)
          return regErr;
        else begin
          if (r.write)
            word <= applyStrb(word, r.wdata, r.wstrb);
          return regOk(word);
        end
      endmethod
    endinterface;

  TlulSlavePins#(8, 32, 4) sl <- mkTlulBind(rf);

  method Action aIn(Bool av, Bit#(3) op, Bit#(2) sz, Bit#(4) src, Bit#(8) addr,
                    Bit#(4) mask, Bit#(32) data, Bool corrupt) =
    sl.a_in(av, op, 3'b0, sz, src, addr, mask, data, corrupt);
  method Bool     aReady   = sl.a_ready;
  method Bool     dValid   = sl.d_valid;
  method Bit#(3)  dOpcode  = sl.d_opcode;
  method Bit#(4)  dSource  = sl.d_source;
  method Bool     dDenied  = sl.d_denied;
  method Bit#(32) dData    = sl.d_data;
  method Bool     dCorrupt = sl.d_corrupt;
  method Action   dIn(Bool dr) = sl.d_in(dr);
endmodule

endpackage
