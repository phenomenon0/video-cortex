#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-textiles-lib-15-sequins
// Fish-scale sequin embroidery on folded garnet silk, with pierced cups and anchoring thread.
// WebGL2 fullscreen pass. Set uResolution to drawing-buffer pixels.
precision highp float;
precision highp int;
uniform vec2 uResolution;
out vec4 fragColor;

float hash(vec2 p) {
    uvec2 cell=uvec2(ivec2(floor(p)));
    uint h=(cell.x+731u)*15485863u ^ (cell.y+1871u)*32452843u;
    h=(h^(h>>13u))*49979687u;
    h=(h^(h>>16u))*67867967u;
    return float((h^(h>>11u))>>8u)/16777216.;
}

float noise(vec2 p) {
    vec2 i=floor(p), f=fract(p);
    f=f*f*(3.-2.*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),
               mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}

mat2 rotate(float a) { return mat2(cos(a),sin(a),-sin(a),cos(a)); }
uniform float uTime,uOpen;
uniform int uCamMode,uLightMode;
const float tau=6.2831853;
float g(float x){return exp(-x*x);}
float mask(float d,float w){return 1.-smoothstep(-w,w,d);}
vec3 studio(vec3 r,float t){
 if(uLightMode==2)r=vec3(r.z,r.y,-r.x);
 if(uLightMode==3)r=vec3(r.x,-r.z,r.y);
 vec2 a=r.xy-vec2(.44*cos(t),.32*sin(t));
 float blinds=.77+.23*smoothstep(.016,.078,abs(fract(a.y*3.2+.31*a.x)-.5));
 float panel=blinds*mask(abs(a.x+.36*a.y+.28)-.16,.092)*mask(abs(a.y)-.64,.15);
 float bar=g((a.y-.32*a.x-.38)/.065);
 float card=mask(abs(a.y+.52*a.x+.46)-.078,.04);
 float glint=g((a.x-.28)/.064)*g((a.y+.24)/.31);
 return vec3(.022,.018,.027)+vec3(.66,.78,1.)*card+vec3(2.8)*glint
 +vec3(.083,.044,.038)*sin(7.*a.y+3.*a.x)*sin(7.*a.y+3.*a.x)+vec3(.11,.14,.22)*smoothstep(-.2,.68,r.x)
 +vec3(.61,.31,.17)*g((a.x+.23*a.y-.63)/.042)
 +vec3(.24,.31,.43)*g((a.x-.35*a.y+.72)/.103)
 +vec3(1.27,1.29,1.42)*panel+vec3(2.,1.4,.78)*bar;
}
// Five-end warp satin. Every pick advances the binding by two ends.
vec3 satin(vec2 uv,float h,float w,float t){
 vec2 loom=uv*vec2(16.,14.);
 loom+=.23*vec2(noise(uv*2.3),noise(uv*2.8+7.));
 vec2 cell=floor(loom);
 vec2 xy=fract(loom)-.5;
 float bind=mod(cell.x-2.*cell.y,5.);
 float swap=mask(max(abs(xy.x)-.47,abs(xy.y)-.43),.12)*mask(bind-.5,.1);
 float crossSection=mix(xy.x,xy.y,swap);
 float aa=1.-smoothstep(.17,.42,w*16.);
 float gap=1.-.55*smoothstep(.25,.52,abs(crossSection));
 float tangent=mix(.24*cos(uv.x*.58)+.19*sin(t),h-.33*cos(t),swap);
 float sheen=g((tangent+.21*crossSection)/.29)*g((h-.37*cos(t)+.28)/.54);
 float broken=.82+.31*hash(cell)+.17*noise(uv*9.);
 float nap=mix(.88,broken*gap*(.91+.09*cos(31.*crossSection+loom.y)),aa);
 float valley=.45+.55*smoothstep(-.98,.86,cos(.69*uv.x/1.12+.43));
 vec3 silk=vec3(.117,.0068,.022)*(.69-.41*h+.28*sin(t)*h);
 silk+=vec3(.22,.041,.071)*sheen*mix(.16,1.,nap);
 if(uLightMode==2)silk*=.31+1.34*max(0.,h+.13);
 if(uLightMode==3)silk+=vec3(.26,.025,.037)*(.83-.5*nap);
 return silk*nap*valley;
}
float innerEdge(vec2 id,float side){
 float u=(id.x+.5*mod(id.y,2.))*2.28+.034*(hash(id)-.5);
 float x=u/1.12;
 for(int k=0;k<3;k++)x=(u+.084*sin(1.38*x+.86))/1.12;
 float tilt=.72*sin(.69*x+.43)+.108*(hash(id)-.5);
 return x-side*inversesqrt(1.+tilt*tilt);
}
vec3 shade(vec2 p,float w){
 float t=tau*fract(uTime/3.);
 vec2 uv=rotate(-.34)*p;
 float X=uv.x;
 float h=.72*sin(.69*X+.43);
 uv.x=1.12*X-.084*sin(1.38*X+.86);
 uv.y+=.31*sin(.58*uv.x);
 vec3 c=satin(uv,h,w,t);
 for(int j=-1;j<=1;j++){
 float y=floor(uv.y/1.21+.5)+float(j),off=.5*mod(y,2.);
 for(int i=-1;i<=1;i++){
 vec2 id=vec2(floor(uv.x/2.28-off+.5)+float(i),y);
 if(y>3.0+.62*sin(.88*id.x)||y< -3.0+.68*cos(.78*id.x))continue;
 vec2 rnd=vec2(hash(id),hash(id+98.))-.5;
 vec2 ctr=(id+vec2(off,0))*vec2(2.28,1.21)+.034*rnd;
 vec2 q=uv-ctr;
 q.y-=.31*(sin(.58*uv.x)-sin(.58*ctr.x));
 // Invert the arc-length chart at the needle, then project a rigid cup.
 float x0=ctr.x/1.12;
 for(int k=0;k<3;k++)x0=(ctr.x+.084*sin(1.38*x0+.86))/1.12;
 float tilt=.72*sin(.69*x0+.43)+.108*rnd.x;
 float lift=.235+.135*rnd.y-.079*cos(.58*ctr.x);
 q.x=(X-x0)*sqrt(1.+tilt*tilt);
 q.y*=sqrt(1.+lift*lift);
 float r=length(q);
 if(r>1.47)continue;
 vec2 axis=vec2(tilt,lift);
 float sd=length(q+vec2(-.07,.113)+.105*axis);
 c*=1.-.74*mask(sd-1.035,.16);
 c*=1.-.49*mask(r-1.,.076);
 float a=atan(q.y,q.x+.00001)+rnd.x;
 float b=floor(a*8./tau+.5)*tau/8.-rnd.x;
 vec2 dir=vec2(cos(b),sin(b));
 float f=dot(dir,q);
 float fold=smoothstep(.445,.626,f);
 float crease=g((f-.535)/.026);
 vec2 slope=axis-.095*q-.38*dir*fold+.058*dir*crease;
 slope+=.034*vec2(sin(8.*q.y+2.*q.x),cos(6.*q.x-3.*q.y));
 // Roll marks and shallow dents on the metallized film, resolved in cup space.
 vec2 local=rotate(3.*rnd.x)*q+ctr;
 float fine=1.-smoothstep(.005,.024,w);
 float grain=noise(local*52.)-.5;
 float streak=noise(local*vec2(3.,82.))-.5;
 float damage=noise(local*13.)-.5;
 slope+=vec2(noise(local*6.)-.5,damage)*.022+(.008+.011*fine)*vec2(grain,streak);
 slope+=.023*dir*sin(39.*f+6.*rnd.x)*fold;
 vec3 n=normalize(vec3(slope,1));
 vec3 R=reflect(vec3(0,0,-1),n);
 float gold=smoothstep(-.52,-.14,sin(.57*id.x+.84*y)+rnd.y*.37);
 vec3 foil=mix(vec3(.76,.136,.098),vec3(.95,.62,.29),gold);
 float light=.44+.56*smoothstep(-1.,.74,cos(.69*x0+.43));
 float textureGain=1.+.13*grain+.08*streak*fine+.052*damage;
 vec3 m=foil*studio(R,t)*(.84+.16*fold)*light*textureGain;
 float cut=abs(sin(4.*(a+.392699)));
 m+=foil*(.016+.17*g(cut/(.028+4.*w)))*fold;
 m*=1.-.26*g((r-.935)/.029);
 m+=foil*(.21+.18*cos(a-2.))*g((r-.953)/.012);
 m+=foil*.061*smoothstep(.38,.50,grain)*fine;
 float wall=length(q-.037*axis);
 vec3 edge=foil*(.033+.52*g((dot(q,vec2(.71,.71))-.82)/.17));
 c=mix(c,edge,mask(min(wall,r)-1.,w));
 m+=foil*(.12+.63*g((cos(a+t)-.43)/.49))*g((r-.989)/(.008+w*.44));
 m+=foil*.24*g((r-.111)/(.006+w*.44));
 vec3 bore=mix(vec3(.008,.003,.004),foil*.14,mask(.081-length(q+.029*axis),w));
 m=mix(bore,m,1.-mask(r-.105,w));
 c=mix(c,m,mask(r-1.,w));
 // The taut bridge touches the upturned lip, then sinks into a needle pit.
 vec2 left=id+vec2(2.*off-1.,1.);
 float midpoint=.5*(innerEdge(left,-1.)+innerEdge(left+vec2(1,0),1.));
 float lean=(midpoint-x0)*sqrt(1.+tilt*tilt)/1.078;
 float along=clamp(q.y,.032,1.074);
 float crossY=q.x-lean*along-.006*sin(3.14*along);
 float d=length(vec2(crossY,q.y-along));
 float pit=length(q-vec2(lean,1.078));
 c*=1.-.83*mask(pit-.037,.026+w);
 float gap=.012+.053*sin(clamp(along,0.,1.)*3.14159);
 float shadow=length(vec2(crossY-gap*(.58-.38*cos(t)),q.y-along+.7*gap));
 c*=1.-.68*mask(shadow-.035,w+.54*gap);
 c*=1.-.43*mask(d-.034,w+.018);
 float z=crossY/.032;
 float spin=along*78.+1.7*z+6.*rnd.x;
 float visible=1.-smoothstep(.014,.038,w);
 float cord=.84+.16*cos(spin)*visible;
 float fibre=cos(2.0*spin+2.*z)*visible;
 float sheen=g((z+.32+.22*sin(spin)*visible)/.43);
 vec3 yarn=vec3(.36,.117,.041)*(.45+.55*cord-.38*min(z*z,1.)+.104*fibre)
          +vec3(.9,.57,.28)*sheen*(.49+.46*visible*cos(spin-.56));
 yarn*=smoothstep(.0,.148,along)*(1.-.82*smoothstep(.98,1.074,along));
 c=mix(c,yarn,mask(d-.033*cord,w));
 }}
 return c;
}
// ACES fit by Krzysztof Narkowicz
void main(){
 float w=(uCamMode==1?4.9:13.3)/max(1.,min(uResolution.x,uResolution.y));
 vec3 c=shade((gl_FragCoord.xy-.5*uResolution)*w,w*.75);
 if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 c+=.002;
 fragColor=vec4(sqrt(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.)),1.);
}
