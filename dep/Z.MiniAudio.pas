{ ****************************************************************************** }
{ * Z.MiniAudio                                                             * }
{ * ------------------------------------------------------------------------ * }
{ * Build/verification unit for the whole library.                           * }
{ *                                                                          * }
{ * Delphi does not re-export identifiers across units, so applications must  * }
{ * list the concrete units they use (Z.MiniAudio.Device, ...Wav, ...). This  * }
{ * unit exists so a single compile of it proves that every unit of the port  * }
{ * still builds together on a given target.                                  * }
{ *                                                                          * }
{ * Pascal port of miniaudio 0.11.26 (https://github.com/mackron/miniaudio).  * }
{ * The public API keeps miniaudio's naming so the C documentation stays      * }
{ * applicable; Pascal friendly aliases are provided where they help.         * }
{ ****************************************************************************** }

unit Z.MiniAudio;

{$DEFINE FPC_DELPHI_MODE}
{$I Z.Define.inc}

interface

uses
  Z.MiniAudio.Types,
  Z.MiniAudio.Utils,
  Z.MiniAudio.Convert,
  Z.MiniAudio.RingBuffer,
  Z.MiniAudio.DataSource,
  Z.MiniAudio.PcmSource,
  Z.MiniAudio.Wav,
  Z.MiniAudio.Flac,
  Z.MiniAudio.Mp3,
  Z.MiniAudio.AAC,
  Z.MiniAudio.Opus,
  Z.MiniAudio.Decoder,
  Z.MiniAudio.Encoder,
  Z.MiniAudio.ResourceManager,
  Z.MiniAudio.Generation,
  Z.MiniAudio.ChannelConverter,
  Z.MiniAudio.Engine,
  Z.MiniAudio.Spatializer,
  Z.MiniAudio.NodeGraph,
  Z.MiniAudio.Resampler,
  Z.MiniAudio.Filters,
  Z.MiniAudio.Gain,
  Z.MiniAudio.Vfs,
  Z.MiniAudio.Jobs,
  Z.MiniAudio.PagedBuffer,
  Z.MiniAudio.Pcm,
  Z.MiniAudio.Device;

const
  { Version of the Pascal port. The upstream C version is reported separately
    so bug reports can tell the two apart. }
  MA_PASCAL_PORT_VERSION = '1.0.0';
  MA_UPSTREAM_VERSION    = '0.11.26';

implementation

end.




