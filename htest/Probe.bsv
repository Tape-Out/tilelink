package Probe;

import TilelinkCfg::*;
import RegIf::*;
import Tilelink::*;

(* synthesize *)
module mkTlulBindProbe(TlulSlavePins#(AW, DW, 4));
  let stub = interface RegIf;
    method ActionValue#(RegRsp#(DW)) access(RegReq#(AW, DW) r);
      return RegRsp { rdata: zeroExtend(r.addr), err: False };
    endmethod
  endinterface;
  let sl <- mkTlulBind(stub);
  return sl;
endmodule

endpackage
